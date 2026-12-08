import SwiftUI

/// Today's steps, with what's left to reach the goal.
struct TodayView: View {
    @State private var steps = StepCache.shared.best()
    @Environment(\.scenePhase) private var scenePhase

    private var remaining: Int { StepGoal.remaining(after: steps) }

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)

            Text(steps.stepsText)
                .font(.system(size: 52, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText())

            Text("steps today")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            ProgressBar(progress: StepGoal.progress(for: steps))
                .frame(height: 4)
                .padding(.horizontal, 8)

            Text(remaining > 0 ? "\(remaining.stepsText) to go" : "Goal reached")
                .font(.footnote.weight(.medium))
                .foregroundStyle(remaining > 0 ? Color.secondary : Theme.accent)
                .monospacedDigit()
        }
        .padding(.bottom, 4)
        .animation(.snappy, value: steps)
        .task { await reload() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await reload() } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .stepsDidChange)) { _ in
            steps = StepCache.shared.best()
        }
    }

    private func reload() async {
        steps = await StepSync.shared.refreshToday()
    }
}

struct ProgressBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.15))
                Capsule()
                    .fill(Theme.accent)
                    .frame(width: max(geometry.size.width * progress, progress > 0 ? 4 : 0))
            }
        }
    }
}

#Preview {
    TodayView()
}
