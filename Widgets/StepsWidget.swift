import SwiftUI
import WidgetKit

// One widget source shared by the iPhone and Apple Watch widget extensions.
// Every family shows steps taken above the steps still needed to reach the
// daily goal. The larger families also show roughly how far and how long a
// walk that is, at the recent walking pace.

struct StepsEntry: TimelineEntry {
    let date: Date
    let steps: Int
    var pace: WalkingPace = .typical

    var remaining: Int { StepGoal.remaining(after: steps) }

    /// "≈ 2.7 km · 34 min", or nil once the goal is reached.
    var remainingWalkText: String? {
        pace.remainingText(for: remaining).map { "≈ \($0)" }
    }
}

struct StepsProvider: TimelineProvider {
    func placeholder(in context: Context) -> StepsEntry {
        StepsEntry(date: .now, steps: 6_420)
    }

    func getSnapshot(in context: Context, completion: @escaping (StepsEntry) -> Void) {
        if context.isPreview {
            completion(placeholder(in: context))
            return
        }
        Task { completion(await currentEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StepsEntry>) -> Void) {
        Task {
            let entry = await currentEntry()
            let calendar = Calendar.current
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: entry.date))
                ?? entry.date.addingTimeInterval(86_400)
            let nextRefresh = calendar.date(byAdding: .minute, value: 15, to: entry.date)
                ?? entry.date.addingTimeInterval(900)

            // A zero entry at midnight so yesterday's count doesn't linger.
            let entries = [entry, StepsEntry(date: tomorrow, steps: 0, pace: entry.pace)]
            completion(Timeline(entries: entries, policy: .after(min(nextRefresh, tomorrow))))
        }
    }

    /// Reads HealthKit directly when it can. HealthKit is unreadable while an
    /// iPhone is locked, so fall back to the count the app last saved.
    private func currentEntry() async -> StepsEntry {
        let now = Date.now
        let fresh = try? await StepStore.shared.todaySteps(now: now)
        if let fresh {
            StepCache.shared.recordLocal(fresh, day: now)
        }
        let pace = await StepStore.shared.currentPace(now: now)
        return StepsEntry(date: now, steps: StepCache.shared.best(on: now, fresh: fresh), pace: pace)
    }
}

struct StepsWidget: Widget {
    let kind = "StepsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StepsProvider()) { entry in
            StepsWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Steps")
        .description("Steps today, how many are left to reach 10,000, and about how far and how long a walk that is.")
        .supportedFamilies(Self.families)
    }

    #if os(watchOS)
    static let families: [WidgetFamily] = [.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline]
    #else
    static let families: [WidgetFamily] = [.systemSmall, .accessoryRectangular, .accessoryCircular, .accessoryInline]
    #endif
}

@main
struct TwoStepWidgets: WidgetBundle {
    var body: some Widget {
        StepsWidget()
    }
}

// MARK: Views

struct StepsWidgetView: View {
    let entry: StepsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
        case .accessoryRectangular:
            rectangular
        case .accessoryInline:
            inline
        #if os(watchOS)
        case .accessoryCorner:
            corner
        #endif
        default:
            small
        }
    }

    private var remainingText: String {
        entry.remaining > 0 ? "\(entry.remaining.stepsText) to go" : "Goal reached"
    }

    /// Home screen: big count, what's left underneath, a thin progress line.
    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Steps")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            Text(entry.steps.stepsText)
                .font(.system(size: 36, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            VStack(alignment: .leading, spacing: 1) {
                Text(remainingText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(entry.remaining > 0 ? Color.secondary : Theme.accent)

                if let walk = entry.remainingWalkText {
                    Text(walk)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .monospacedDigit()
            .padding(.bottom, 10)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: geometry.size.width * StepGoal.progress(for: entry.steps))
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Lock Screen and watch face: steps, what's left, and (until the goal
    /// is reached) about how far and how long that is.
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(entry.steps.stepsText) steps")
                .font(.headline)
                .widgetAccentable()
            Text(remainingText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let walk = entry.remainingWalkText {
                Text(walk)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Round slot: taken over remaining, with a rule between.
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 2) {
                Text(entry.steps.compactStepsText)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .widgetAccentable()
                Rectangle()
                    .frame(width: 22, height: 1)
                    .opacity(0.5)
                Text(entry.remaining > 0 ? entry.remaining.compactStepsText : "Done")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .minimumScaleFactor(0.6)
            .padding(4)
        }
    }

    private var inline: some View {
        Text("\(entry.steps.stepsText) steps · \(remainingText)")
    }

    #if os(watchOS)
    private var corner: some View {
        Text(entry.steps.compactStepsText)
            .font(.system(size: 18, weight: .semibold, design: .rounded))
            .widgetAccentable()
            .widgetLabel {
                Text(remainingText)
            }
    }
    #endif
}

#Preview(as: .accessoryRectangular) {
    StepsWidget()
} timeline: {
    StepsEntry(date: .now, steps: 6_420)
    StepsEntry(date: .now, steps: 10_480)
}
