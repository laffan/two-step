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
    static let bucketMinutes = 10

    let healthStore = HKHealthStore()
    let stepType = HKObjectType.quantityType(forIdentifier: .stepCount)!

    private var observer: HKObserverQuery?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    // MARK: Authorization

    /// Asks once for read access to steps. HealthKit never says whether read
    /// access was denied; a denied app simply sees no data.
    func requestAuthorization() async {
        guard isAvailable else { return }
        do {
            try await healthStore.requestAuthorization(toShare: [], read: [stepType])
        } catch {
            // Nothing useful to do; queries will return no data.
        }
    }

    // MARK: Totals

    /// Deduplicated steps between two dates.
    func steps(from start: Date, to end: Date) async throws -> Int {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: stepType,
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
                let value = statistics?.sumQuantity()?.doubleValue(for: .count()) ?? 0
                continuation.resume(returning: Int(value.rounded()))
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
