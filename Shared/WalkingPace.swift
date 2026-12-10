import Foundation

/// How fast and how far someone usually walks, used to turn the steps left
/// to the goal into an approximate distance and walking time.
struct WalkingPace: Codable, Equatable {
    /// Average steps per minute while walking.
    var stepsPerMinute: Double
    /// Average distance covered by one step.
    var metersPerStep: Double
    /// When the pace was worked out.
    var measuredAt: Date

    /// Days of history the pace is averaged over.
    static let sampleDays = 7
    /// A minute with at least this many steps counts as a walking minute.
    static let walkingMinuteThreshold = 60.0
    /// Fewer walking minutes than this and the typical pace is used instead.
    static let minimumWalkingMinutes = 30
    /// Fewer steps than this and the typical stride is used instead.
    static let minimumStepsForStride = 2_000.0
    /// How long a saved pace is reused before it's worked out again.
    static let maxAge: TimeInterval = 3 * 60 * 60

    /// Used when there isn't enough Health data: about 100 steps a minute
    /// and a 0.76 m (2.5 ft) stride.
    static let typical = WalkingPace(stepsPerMinute: 100, metersPerStep: 0.762, measuredAt: .distantPast)

    /// Approximate distance in meters to walk `steps`.
    func meters(for steps: Int) -> Double {
        Double(steps) * metersPerStep
    }

    /// Approximate walking time in seconds for `steps`.
    func seconds(for steps: Int) -> TimeInterval {
        guard stepsPerMinute > 0 else { return 0 }
        return Double(steps) / stepsPerMinute * 60
    }

    /// "2.7 km · 34 min" (or miles, by region) for the steps left, or nil
    /// when there's nothing left to walk.
    func remainingText(for steps: Int) -> String? {
        guard steps > 0 else { return nil }
        return "\(distanceText(for: steps)) · \(durationText(for: steps))"
    }

    /// "2.7 km" or "1.7 mi", following the region's measurement system.
    func distanceText(for steps: Int) -> String {
        let meters = Measurement(value: meters(for: steps), unit: UnitLength.meters)
        let unit: UnitLength = Locale.current.measurementSystem == .metric ? .kilometers : .miles
        return meters.converted(to: unit)
            .formatted(.measurement(width: .abbreviated,
                                    usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(1))))
    }

    /// "34 min" or "1 hr, 5 min", rounded up to the minute.
    func durationText(for steps: Int) -> String {
        let minutes = max(Int((seconds(for: steps) / 60).rounded(.up)), 1)
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}
