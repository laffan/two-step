import Foundation
import HealthKit

/// One slice of a day's step chart.
struct StepBucket: Identifiable, Hashable {
    let index: Int
    let start: Date
    let end: Date
    let steps: Int

    var id: Int { index }
}

extension Notification.Name {
    /// Posted on the main queue when HealthKit reports new step samples.
    static let stepsDidChange = Notification.Name("TwoStep.stepsDidChange")
}

/// Reads step counts from HealthKit.
///
/// Every number comes from a statistics query (`HKStatisticsQuery` or
/// `HKStatisticsCollectionQuery`) with `.cumulativeSum`. HealthKit merges
/// overlapping samples from iPhone, Apple Watch and other sources for those
/// queries, so a day is counted once whether the phone, the watch, or both
/// were carried. Raw sample queries would double count, so none are used.
final class StepStore {
    static let shared = StepStore()

    /// Length of one chart bar, and the step the selection handles snap to.
    /// 30 minutes gives 48 bars a day, wide enough to read as bars on a
    /// phone (at 10 minutes they were about 2 points wide and looked like dots).
    static let bucketMinutes = 30

    let healthStore = HKHealthStore()
    let stepType = HKObjectType.quantityType(forIdentifier: .stepCount)!
    let distanceType = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning)!

    private var observer: HKObserverQuery?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Authorization

    /// Asks once for read access to steps and walking distance (distance is
    /// only used to estimate stride length). HealthKit never says whether read
    /// access was denied; a denied app simply sees no data.
    func requestAuthorization() async {
        guard isAvailable else { return }
        do {
            try await healthStore.requestAuthorization(toShare: [], read: [stepType, distanceType])
        } catch {
            // Nothing useful to do; queries will return no data.
        }
    }

    // MARK: Totals

    /// Deduplicated steps between two dates.
    func steps(from start: Date, to end: Date) async throws -> Int {
        let total = try await sum(of: stepType, unit: .count(), from: start, to: end)
        return Int(total.rounded())
    }

    /// Deduplicated sum of any cumulative quantity between two dates.
    func sum(of type: HKQuantityType, unit: HKUnit, from start: Date, to end: Date) async throws -> Double {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type,
                                          quantitySamplePredicate: predicate,
                                          options: .cumulativeSum) { _, statistics, error in
                if let error {
                    if let hkError = error as? HKError, hkError.code == .errorNoData {
                        continuation.resume(returning: 0)
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                continuation.resume(returning: statistics?.sumQuantity()?.doubleValue(for: unit) ?? 0)
            }
            healthStore.execute(query)
        }
    }

    /// Deduplicated steps so far today.
    func todaySteps(now: Date = .now) async throws -> Int {
        let start = Calendar.current.startOfDay(for: now)
        return try await steps(from: start, to: now)
    }

    // MARK: Chart buckets

    /// The day's steps in fixed slices of `bucketMinutes`, midnight to midnight.
    /// Slices with no samples come back as zero so the chart has no gaps.
    func buckets(for day: Date) async throws -> [StepBucket] {
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }

        let interval = TimeInterval(Self.bucketMinutes * 60)
        let count = Int((dayEnd.timeIntervalSince(dayStart) / interval).rounded(.up))
        var totals = Array(repeating: 0.0, count: count)

        let predicate = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: [])
        let collection: HKStatisticsCollection? = try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(quantityType: stepType,
                                                    quantitySamplePredicate: predicate,
                                                    options: .cumulativeSum,
                                                    anchorDate: dayStart,
                                                    intervalComponents: DateComponents(minute: Self.bucketMinutes))
            query.initialResultsHandler = { _, results, error in
                if let error {
                    if let hkError = error as? HKError, hkError.code == .errorNoData {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                continuation.resume(returning: results)
            }
            healthStore.execute(query)
        }

        collection?.enumerateStatistics(from: dayStart, to: dayEnd) { statistics, _ in
            guard let quantity = statistics.sumQuantity() else { return }
            let index = Int((statistics.startDate.timeIntervalSince(dayStart) / interval).rounded(.down))
            guard totals.indices.contains(index) else { return }
            totals[index] += quantity.doubleValue(for: .count())
        }

        return totals.enumerated().map { index, value in
            let start = dayStart.addingTimeInterval(Double(index) * interval)
            return StepBucket(index: index,
                              start: start,
                              end: start.addingTimeInterval(interval),
                              steps: Int(value.rounded()))
        }
    }

    // MARK: Daily totals

    /// Deduplicated steps for each calendar day from `start` up to `end`,
    /// keyed by the day's midnight. Days with no samples are left out.
    func dailyTotals(from start: Date, to end: Date) async throws -> [Date: Int] {
        let calendar = Calendar.current
        let anchor = calendar.startOfDay(for: start)
        guard end > anchor else { return [:] }
        let collection = try await statisticsCollection(of: stepType,
                                                        from: anchor,
                                                        to: end,
                                                        interval: DateComponents(day: 1))
        var totals: [Date: Int] = [:]
        collection?.enumerateStatistics(from: anchor, to: end) { statistics, _ in
            guard let quantity = statistics.sumQuantity() else { return }
            let day = calendar.startOfDay(for: statistics.startDate)
            totals[day, default: 0] += Int(quantity.doubleValue(for: .count()).rounded())
        }
        return totals
    }

    // MARK: Walking pace

    /// Recent walking pace and stride, from the last `days` days.
    ///
    /// - Pace: steps per minute averaged over the minutes that look like
    ///   walking (at least `WalkingPace.walkingMinuteThreshold` steps), so
    ///   time spent standing still doesn't drag the average down.
    /// - Stride: walking and running distance divided by steps over the same
    ///   days. Both are deduplicated statistics, like every other count here.
    ///
    /// Falls back to typical values (see `WalkingPace.typical`) for either
    /// part when there isn't enough data, or distance can't be read.
    func walkingPace(days: Int = WalkingPace.sampleDays, now: Date = .now) async throws -> WalkingPace {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now.addingTimeInterval(Double(-days) * 86_400)
        let anchor = calendar.startOfDay(for: start)

        let minutes = try await statisticsCollection(of: stepType,
                                                     from: anchor,
                                                     to: now,
                                                     interval: DateComponents(minute: 1))
        var walkingSteps = 0.0
        var walkingMinutes = 0
        minutes?.enumerateStatistics(from: start, to: now) { statistics, _ in
            guard let value = statistics.sumQuantity()?.doubleValue(for: .count()),
                  value >= WalkingPace.walkingMinuteThreshold else { return }
            walkingSteps += value
            walkingMinutes += 1
        }

        let totalSteps = try await sum(of: stepType, unit: .count(), from: start, to: now)
        // Distance may be unauthorized; that only costs the measured stride.
        let totalMeters = (try? await sum(of: distanceType, unit: .meter(), from: start, to: now)) ?? 0

        let typical = WalkingPace.typical
        var stepsPerMinute = typical.stepsPerMinute
        if walkingMinutes >= WalkingPace.minimumWalkingMinutes {
            stepsPerMinute = walkingSteps / Double(walkingMinutes)
        }
        var metersPerStep = typical.metersPerStep
        if totalSteps >= WalkingPace.minimumStepsForStride, totalMeters > 0 {
            metersPerStep = min(max(totalMeters / totalSteps, 0.4), 1.2)
        }
        return WalkingPace(stepsPerMinute: stepsPerMinute, metersPerStep: metersPerStep, measuredAt: now)
    }

    /// The pace saved in the App Group if it is recent, otherwise a fresh
    /// one from HealthKit (saved for next time). If HealthKit can't be read,
    /// for example while the iPhone is locked, the last saved pace is used,
    /// however old, and failing that typical values.
    func currentPace(now: Date = .now) async -> WalkingPace {
        let saved = StepCache.shared.pace
        if let saved, now.timeIntervalSince(saved.measuredAt) < WalkingPace.maxAge, saved.measuredAt <= now {
            return saved
        }
        if let fresh = try? await walkingPace(now: now) {
            StepCache.shared.recordPace(fresh)
            return fresh
        }
        return saved ?? .typical
    }

    // MARK: Collections

    private func statisticsCollection(of type: HKQuantityType,
                                      from start: Date,
                                      to end: Date,
                                      interval: DateComponents) async throws -> HKStatisticsCollection? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(quantityType: type,
                                                    quantitySamplePredicate: predicate,
                                                    options: .cumulativeSum,
                                                    anchorDate: start,
                                                    intervalComponents: interval)
            query.initialResultsHandler = { _, results, error in
                if let error {
                    if let hkError = error as? HKError, hkError.code == .errorNoData {
                        continuation.resume(returning: nil)
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                continuation.resume(returning: results)
            }
            healthStore.execute(query)
        }
    }

    // MARK: Updates

    /// Watches for new step samples, including while the app is in the
    /// background (HealthKit wakes the app at most about once an hour for
    /// steps). `handler` runs for every change; HealthKit is told the change
    /// was handled once it returns.
    func startObserving(_ handler: @escaping () async -> Void) {
        guard isAvailable, observer == nil else { return }

        let query = HKObserverQuery(sampleType: stepType, predicate: nil) { _, completion, error in
            guard error == nil else {
                completion()
                return
            }
            Task {
                await handler()
                await MainActor.run {
                    NotificationCenter.default.post(name: .stepsDidChange, object: nil)
                }
                completion()
            }
        }
        observer = query
        healthStore.execute(query)
        healthStore.enableBackgroundDelivery(for: stepType, frequency: .hourly) { _, _ in }
    }
}
