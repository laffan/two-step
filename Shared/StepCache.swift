import Foundation

/// Today's step count saved in the App Group, so widgets have a number even
/// when HealthKit can't be read (for example while the iPhone is locked).
///
/// Two values are kept per device:
/// - `local`: the latest count this device read from its own HealthKit store.
/// - `companion`: the latest count the paired device sent over
///   WatchConnectivity (only the watch receives one, from the iPhone).
///
/// Each is a deduplicated total for the same day, so the larger one is the
/// more complete. That covers days when only one device was carried: the
/// watch's own store may not have the iPhone's steps yet, but the iPhone's
/// total will.
struct StepCache {
    static let shared = StepCache()

    private let defaults = UserDefaults(suiteName: StepGoal.appGroup) ?? .standard

    private enum Key {
        static let localSteps = "localSteps"
        static let localDay = "localDay"
        static let companionSteps = "companionSteps"
        static let companionDay = "companionDay"
        static let pace = "walkingPace"
    }

    func recordLocal(_ steps: Int, day: Date = .now) {
        defaults.set(steps, forKey: Key.localSteps)
        defaults.set(Calendar.current.startOfDay(for: day).timeIntervalSince1970, forKey: Key.localDay)
    }

    func recordCompanion(_ steps: Int, day: Date) {
        defaults.set(steps, forKey: Key.companionSteps)
        defaults.set(Calendar.current.startOfDay(for: day).timeIntervalSince1970, forKey: Key.companionDay)
    }

    func local(on day: Date = .now) -> Int? {
        value(steps: Key.localSteps, day: Key.localDay, on: day)
    }

    func companion(on day: Date = .now) -> Int? {
        value(steps: Key.companionSteps, day: Key.companionDay, on: day)
    }

    /// The best known count for `day`: the larger of this device's and the
    /// paired device's totals.
    func best(on day: Date = .now, fresh local: Int? = nil) -> Int {
        max(local ?? self.local(on: day) ?? 0, companion(on: day) ?? 0)
    }

    /// The last walking pace worked out from HealthKit, so widgets can still
    /// estimate distance and time while HealthKit can't be read.
    var pace: WalkingPace? {
        guard let data = defaults.data(forKey: Key.pace) else { return nil }
        return try? JSONDecoder().decode(WalkingPace.self, from: data)
    }

    func recordPace(_ pace: WalkingPace) {
        guard let data = try? JSONEncoder().encode(pace) else { return }
        defaults.set(data, forKey: Key.pace)
    }

    private func value(steps stepsKey: String, day dayKey: String, on day: Date) -> Int? {
        guard defaults.object(forKey: stepsKey) != nil else { return nil }
        let savedDay = Date(timeIntervalSince1970: defaults.double(forKey: dayKey))
        guard Calendar.current.isDate(savedDay, inSameDayAs: day) else { return nil }
        return defaults.integer(forKey: stepsKey)
    }
}
