import Foundation
import Observation

@MainActor
@Observable
final class DayModel {
    /// Midnight of the day on screen.
    private(set) var day: Date
    private(set) var buckets: [StepBucket] = []
    private(set) var dayTotal = 0
    private(set) var isLoading = false
    private(set) var failed = false

    /// Selection boundaries, as indices between buckets: the range covers
    /// `buckets[lower..<upper]`. Kept when moving between days, so the same
    /// stretch of time can be compared day to day.
    var lower = 0
    var upper = DayModel.bucketsPerDay

    static let bucketsPerDay = 24 * 60 / StepStore.bucketMinutes

    private let calendar = Calendar.current
    @ObservationIgnored private var showingToday = true

    init() {
        day = Calendar.current.startOfDay(for: .now)
    }

    var dayEnd: Date {
        calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
    }

    var isToday: Bool { calendar.isDateInToday(day) }

    var bucketCount: Int { max(buckets.count, 1) }

    var isFullDay: Bool { lower == 0 && upper >= buckets.count }

    var selectionStart: Date { boundaryDate(lower) }
    var selectionEnd: Date { boundaryDate(upper) }

    /// The number shown for the selection. For the whole day this is the
    /// day's total from a single statistics query, which matches the Health
    /// app; for part of the day it is the sum of the selected bars.
    var displayedSteps: Int {
        isFullDay ? dayTotal : selectedSteps
    }

    /// Steps in the selected bars.
    var selectedSteps: Int {
        guard !buckets.isEmpty else { return 0 }
        let lo = min(max(lower, 0), buckets.count)
        let hi = min(max(upper, lo), buckets.count)
        return buckets[lo..<hi].reduce(0) { $0 + $1.steps }
    }

    func boundaryDate(_ index: Int) -> Date {
        let interval = TimeInterval(StepStore.bucketMinutes * 60)
        return min(day.addingTimeInterval(Double(index) * interval), dayEnd)
    }

    func selectAll() {
        lower = 0
        upper = bucketCount
    }

    func move(byDays offset: Int) async {
        guard let next = calendar.date(byAdding: .day, value: offset, to: day),
              next <= calendar.startOfDay(for: .now) else { return }
        day = next
        await load()
    }

    /// Puts `date`'s day on screen, for the month calendar. The day view
    /// loads it when it appears. Future days open today.
    func show(_ date: Date) {
        day = min(calendar.startOfDay(for: date), calendar.startOfDay(for: .now))
    }

    func goToToday() async {
        day = calendar.startOfDay(for: .now)
        await load()
    }

    /// Reloads the day on screen. If it was showing today and midnight has
    /// passed since, moves to the new today.
    func refresh() async {
        if showingToday && !isToday {
            day = calendar.startOfDay(for: .now)
        }
        await load()
    }

    func load() async {
        let requested = day
        showingToday = isToday
        isLoading = true
        defer { isLoading = false }
        do {
            async let bucketsTask = StepStore.shared.buckets(for: requested)
            let end = calendar.isDateInToday(requested) ? Date.now : dayEnd
            async let totalTask = StepStore.shared.steps(from: requested, to: end)
            let (newBuckets, newTotal) = try await (bucketsTask, totalTask)
            guard requested == day else { return }
            let wasFullDay = isFullDay
            buckets = newBuckets
            dayTotal = newTotal
            failed = false
            if wasFullDay {
                selectAll()
            } else {
                clampSelection()
            }
        } catch {
            guard requested == day else { return }
            failed = true
        }
    }

    private func clampSelection() {
        let count = bucketCount
        upper = min(max(upper, 1), count)
        lower = min(max(lower, 0), upper - 1)
    }
}
