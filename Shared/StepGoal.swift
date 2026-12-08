import SwiftUI

/// Values shared by every target.
enum StepGoal {
    /// The daily target the widgets count toward.
    static let daily = 10_000

    /// App Group shared by each app and its widgets. Change this (and the
    /// entitlements files) if the identifier is taken on your team.
    static let appGroup = "group.com.laffan.twostep"

    /// Steps still needed today, never below zero.
    static func remaining(after steps: Int) -> Int {
        max(daily - steps, 0)
    }

    /// Progress toward the goal, 0...1.
    static func progress(for steps: Int) -> Double {
        min(Double(steps) / Double(daily), 1)
    }
}

enum Theme {
    /// The single accent used for the selected range and progress.
    static let accent = Color(red: 0.24, green: 0.66, blue: 0.48)
}

extension Int {
    /// "8,412"
    var stepsText: String { formatted(.number) }

    /// "8.4K" for tight spaces.
    var compactStepsText: String {
        self < 1_000 ? formatted(.number) : formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
    }
}
