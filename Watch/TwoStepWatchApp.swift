import SwiftUI

@main
struct TwoStepWatchApp: App {
    init() {
        StepSync.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            TodayView()
        }
        .backgroundTask(.watchConnectivity) {
            // Lets the iPhone's latest count arrive while the app isn't open,
            // so complications stay current.
            await StepSync.shared.drainPendingContent()
        }
    }
}
