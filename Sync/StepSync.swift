import Foundation
import WatchConnectivity
import WidgetKit

/// Keeps today's count fresh in the App Group, on the widgets, and (from the
/// iPhone) on the watch. Compiled into the iPhone and watch apps only.
final class StepSync: NSObject {
    static let shared = StepSync()

    private var session: WCSession? {
        WCSession.isSupported() ? WCSession.default : nil
    }

    /// Call once at launch.
    func start() {
        if let session {
            session.delegate = self
            session.activate()
        }
        Task {
            await StepStore.shared.requestAuthorization()
            StepStore.shared.startObserving { [weak self] in
                await self?.refreshToday()
            }
            await refreshToday()
        }
    }

    /// Reads today's total, saves it, reloads widgets and tells the watch.
    @discardableResult
    func refreshToday() async -> Int {
        let now = Date.now
        if let steps = try? await StepStore.shared.todaySteps(now: now) {
            StepCache.shared.recordLocal(steps, day: now)
            #if os(iOS)
            sendToWatch(steps: steps, day: now)
            #endif
        }
        // Keeps the walking pace in the App Group fresh while HealthKit is
        // readable, for the widgets' distance and time estimate.
        _ = await StepStore.shared.currentPace(now: now)
        WidgetCenter.shared.reloadAllTimelines()
        return StepCache.shared.best(on: now)
    }

    #if os(iOS)
    private func sendToWatch(steps: Int, day: Date) {
        guard let session,
              session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext([
            "steps": steps,
            "day": Calendar.current.startOfDay(for: day).timeIntervalSince1970,
            "sent": Date.now.timeIntervalSince1970
        ])
    }
    #endif

    #if os(watchOS)
    /// Used by the watch app's WatchConnectivity background task: waits
    /// (briefly) until pending data from the iPhone has been delivered.
    func drainPendingContent() async {
        guard let session else { return }
        if session.activationState != .activated {
            session.delegate = self
            session.activate()
        }
        for _ in 0..<25 where session.hasContentPending {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    fileprivate func receive(_ context: [String: Any]) {
        guard let steps = context["steps"] as? Int,
              let dayStamp = context["day"] as? Double else { return }
        let day = Date(timeIntervalSince1970: dayStamp)
        StepCache.shared.recordCompanion(steps, day: day)
        WidgetCenter.shared.reloadAllTimelines()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .stepsDidChange, object: nil)
        }
    }
    #endif
}

extension StepSync: WCSessionDelegate {
    func session(_ session: WCSession,
                 activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        #if os(watchOS)
        if activationState == .activated {
            receive(session.receivedApplicationContext)
        }
        #else
        if activationState == .activated {
            Task { await refreshToday() }
        }
        #endif
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // Happens when the user switches watches; reconnect to the new one.
        session.activate()
    }
    #endif

    #if os(watchOS)
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receive(applicationContext)
    }
    #endif
}
