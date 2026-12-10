import Foundation
import Observation

/// One month of daily step totals, for the calendar.
@MainActor
@Observable
final class MonthModel {
    /// Midnight of the first day of the month on screen.
    private(set) var month: Date
    /// Steps per day, keyed by the day's midnight. Days without data are absent.
    private(set) var totals: [Date: Int] = [:]
    private(set) var isLoading = false
    private(set) var failed = false

    private let calendar = Calendar.current

    init() {
        month = Self.startOfMonth(.now, calendar: .current)
    }

    var isCurrentMonth: Bool {
        calendar.isDate(month, equalTo: .now, toGranularity: .month)
    }

    var monthEnd: Date {
        calendar.date(byAdding: .month, value: 1, to: month) ?? month.addingTimeInterval(31 * 86_400)
    }

    /// Every day of the month, as midnights.
    var days: [Date] {
        guard let range = calendar.range(of: .day, in: .month, for: month) else { return [] }
        return range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: month) }
    }

    /// Empty cells before the 1st, so it lands under its weekday.
    var leadingBlanks: Int {
        let weekday = calendar.component(.weekday, from: month)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    /// One-letter weekday headings in the order the region starts its week.
    var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    func isFuture(_ day: Date) -> Bool {
        day > calendar.startOfDay(for: .now)
    }

    func steps(on day: Date) -> Int {
        totals[day] ?? 0
    }

    func move(byMonths offset: Int) async {
        guard let next = calendar.date(byAdding: .month, value: offset, to: month),
              next <= Self.startOfMonth(.now, calendar: calendar) else { return }
        month = next
        totals = [:]
        await load()
    }

    func goToCurrentMonth() async {
        month = Self.startOfMonth(.now, calendar: calendar)
        await load()
    }

    /// Reloads the month on screen.
    func load() async {
        let requested = month
        isLoading = true
        defer { isLoading = false }
        do {
            let end = min(monthEnd, .now)
            let newTotals = try await StepStore.shared.dailyTotals(from: requested, to: end)
            guard requested == month else { return }
            totals = newTotals
            failed = false
        } catch {
            guard requested == month else { return }
            failed = true
        }
    }

    private static func startOfMonth(_ date: Date, calendar: Calendar) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? calendar.startOfDay(for: date)
    }
}
