import SwiftUI

/// Switches between the day chart and the month calendar. Tapping a day in
/// the calendar opens it in the day view.
struct RootView: View {
    enum Mode: String {
        case day
        case month
    }

    @SceneStorage("mode") private var mode: Mode = .day
    @State private var dayModel = DayModel()
    @State private var monthModel = MonthModel()

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $mode) {
                Text("Day").tag(Mode.day)
                Text("Month").tag(Mode.month)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 220)
            .padding(.top, 8)

            switch mode {
            case .day:
                DayView(model: dayModel)
            case .month:
                MonthView(model: monthModel) { day in
                    dayModel.show(day)
                    mode = .day
                }
            }
        }
    }
}

#Preview {
    RootView()
}
