import SwiftUI

struct DayView: View {
    @Bindable var model: DayModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 8)

            Spacer(minLength: 24)

            selectionSummary

            StepChart(buckets: model.buckets,
                      dayStart: model.day,
                      dayEnd: model.dayEnd,
                      lower: $model.lower,
                      upper: $model.upper)
                .frame(height: 260)
                .padding(.top, 28)
                .opacity(model.buckets.isEmpty && model.isLoading ? 0.3 : 1)

            Spacer(minLength: 24)

            footer
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
        .task { await model.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.refresh() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .stepsDidChange)) { _ in
            guard model.isToday else { return }
            Task { await model.load() }
        }
    }

    // MARK: Header: day and its total

    private var header: some View {
        HStack {
            Button {
                Task { await model.move(byDays: -1) }
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Previous day")

            Spacer()

            VStack(spacing: 2) {
                Text(dayTitle)
                    .font(.headline)
                Text("\(model.dayTotal.stepsText) steps")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .onTapGesture {
                Task { await model.goToToday() }
            }

            Spacer()

            Button {
                Task { await model.move(byDays: 1) }
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 44)
            }
            .disabled(model.isToday)
            .accessibilityLabel("Next day")
        }
        .tint(.primary)
        .font(.body.weight(.medium))
    }

    private var dayTitle: String {
        if model.isToday { return "Today" }
        if Calendar.current.isDateInYesterday(model.day) { return "Yesterday" }
        return model.day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    // MARK: The selected range

    private var selectionSummary: some View {
        VStack(spacing: 6) {
            Text(model.displayedSteps.stepsText)
                .font(.system(size: 64, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: model.displayedSteps)
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            Text(rangeText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private var rangeText: String {
        if model.isFullDay { return "All day" }
        let style = Date.FormatStyle.dateTime.hour().minute()
        return "\(model.selectionStart.formatted(style)) – \(model.selectionEnd.formatted(style))"
    }

    // MARK: Footer: status and reset

    @ViewBuilder
    private var footer: some View {
        if model.failed {
            Text("Couldn't read steps. Check Two Step's access in the Health app.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        } else if !model.isLoading && model.dayTotal == 0 && model.buckets.allSatisfy({ $0.steps == 0 }) {
            Text("No steps recorded. If that seems wrong, allow Two Step to read Steps in the Health app.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        } else if !model.isFullDay {
            Button("Select whole day") {
                withAnimation(.snappy) { model.selectAll() }
            }
            .font(.footnote.weight(.medium))
            .tint(.secondary)
        } else {
            Text("Drag the handles to measure part of the day")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
    }
}

#Preview {
    DayView(model: DayModel())
}
