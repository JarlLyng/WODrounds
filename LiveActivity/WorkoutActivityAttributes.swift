//
//  WorkoutActivityAttributes.swift
//  WODrounds (app and the WODrounds Live widget extension)
//
//  What the Live Activity shows on the Lock Screen, in the Dynamic Island and in the
//  Watch's Smart Stack (#224). The app sends a new state at each change it can see: the
//  count-in ending, a new round or work/rest phase, a pause, the end. Between those the
//  system counts the time itself from the dates here, so the digits stay right even when
//  the app is not running.
//

#if os(iOS)
import ActivityKit
import Foundation

nonisolated struct WorkoutActivityAttributes: ActivityAttributes {
    enum Mode: String, Codable, Hashable, Sendable {
        case emom, intervals, forTime
    }

    var mode: Mode
    /// Rounds in the workout; 0 for For Time.
    var totalRounds: Int
    /// For Time's cap in seconds, if it has one.
    var capSeconds: Int?

    struct ContentState: Codable, Hashable, Sendable {
        enum Status: String, Codable, Hashable, Sendable {
            case countIn, running, paused, finished
        }

        var status: Status
        var round: Int
        /// Intervals: work (true) or rest. EMOM and For Time: always true.
        var isWork: Bool
        /// Count-in, EMOM and Intervals while running: the current phase, which the system
        /// counts down. For Time while running: from its (pause-adjusted) start to the cap,
        /// or to a day later without a cap, which the system counts up.
        var timerRange: ClosedRange<Date>?
        /// Paused or finished: the time to show, frozen. The phase's time left for EMOM and
        /// Intervals, the time so far for For Time.
        var frozenSeconds: Int?
        /// EMOM and Intervals while running: the whole workout, start to end. Shown once
        /// the state is stale, that is when no update came at the end of the phase,
        /// because the system can still count this one down.
        var workoutRange: ClosedRange<Date>?
    }
}

extension WorkoutActivityAttributes.ContentState {
    /// mm:ss, as the app shows it.
    static func clock(_ seconds: Int) -> String {
        String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
    }
}
#endif
