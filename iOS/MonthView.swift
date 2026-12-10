import SwiftUI

/// A month of days, each a green square whose opacity shows how close that
/// day came to the daily goal: clear at zero, solid at 10,000 or more.
/// Tap a day to open it in the day view.
struct MonthView: View {
    var model: MonthModel
    /// Called with the midnight of a tapped day.
    var onSelectDay: (Date) -> Void

    @Environment(\.scenePhase) private var scenePhase

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.top, 8)

            Spacer(minLength: 24)

            weekdayRow
                .padding(.bottom, 6)

            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(0..<model.leadingBlanks, id: \.self) { _ in
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                }
                ForEach(model.days, id: \.self) { day in
                    DayCell(day: day,
                            steps: model.steps(on: day),
                            isFuture: model.isFuture(day),
                            isToday: Calendar.current.isDateInToday(day))
                        .onTapGesture {
                            guard !model.isFuture(day) else { return }
                            onSelectDay(day)
                        }
                }
            }
            .opacity(model.totals.isEmpty && model.isLoading ? 0.3 : 1)
            .animation(.snappy, value: model.totals)

            Spacer(minLength: 24)

            footer
                .padding(.bottom, 12)
        }
        .padding(.horizontal, 24)
        .task { await model.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await model.load() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .stepsDidChange)) { _ in
            guard model.isCurrentMonth else { return }
            Task { await model.load() }
        }
    }

    // MARK: Header: month and chevrons

    private var header: some View {
        HStack {
            Button {
                Task { await model.move(byMonths: -1) }
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Previous month")

            Spacer()

            Text(model.month.formatted(.dateTime.month(.wide).year()))
                .font(.headline)
                .onTapGesture {
                    Task { await model.goToCurrentMonth() }
                }

            Spacer()

            Button {
                Task { await model.move(byMonths: 1) }
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 44, height: 44)
            }
            .disabled(model.isCurrentMonth)
            .accessibilityLabel("Next month")
        }
        .tint(.primary)
        .font(.body.weight(.medium))
    }

    private var weekdayRow: some View {
        HStack(spacing: 6) {
            ForEach(Array(model.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        if model.failed {
            Text("Couldn't read steps. Check Two Step's access in the Health app.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        } else {
            Text("Darker green is closer to \(StepGoal.daily.stepsText) steps. Tap a day to open it.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
    }
}

/// One day in the month grid.
private struct DayCell: View {
    let day: Date
    let steps: Int
    let isFuture: Bool
    let isToday: Bool

    private var progress: Double { StepGoal.progress(for: steps) }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(isFuture ? 0.02 : 0.05))
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accent.opacity(isFuture ? 0 : progress))
            if isToday {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary, lineWidth: 1.5)
            }
            Text(day.formatted(.dateTime.day()))
                .font(.callout.weight(isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(textStyle)
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityValue(isFuture ? "" : "\(steps.stepsText) steps")
        .accessibilityAddTraits(isFuture ? [] : .isButton)
    }

    private var textStyle: AnyShapeStyle {
        if isFuture { return AnyShapeStyle(.tertiary) }
        // White reads better once the green is mostly opaque.
        return progress >= 0.6 ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary)
    }
}

#Preview {
    MonthView(model: MonthModel()) { _ in }
}
