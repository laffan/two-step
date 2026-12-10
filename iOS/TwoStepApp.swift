import SwiftUI

@main
struct TwoStepApp: App {
    init() {
        // Starts HealthKit observation as early as possible so background
        // deliveries are handled even when iOS launches the app in the
        // background.
        StepSync.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
