//
//  WorkoutControlIntents.swift
//  WODrounds (app and the WODrounds Live widget extension)
//
//  Pause, Resume and Stop, for the Live Activity's buttons and for Siri and Shortcuts
//  (#224). The widget extension draws the buttons; a LiveActivityIntent always runs in the
//  app, so the work is done there, on the one workout WorkoutController holds. The
//  extension only needs the types, which is why the work is left out of it.
//

#if os(iOS)
import AppIntents
import Foundation

nonisolated struct PauseWorkoutIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Pause Workout"
    static let description = IntentDescription("Pauses the EMOM or Intervals workout that is running in WODrounds.")

    init() {}

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await WorkoutController.shared.pauseFromOutside()
        #endif
        return .result()
    }
}

nonisolated struct ResumeWorkoutIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Resume Workout"
    static let description = IntentDescription("Resumes the paused workout in WODrounds.")

    init() {}

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await WorkoutController.shared.resume()
        #endif
        return .result()
    }
}

/// Stop: For Time records the time and goes to Done, as its Stop button does. EMOM and
/// Intervals end the workout, as Cancel does, and the time so far is saved to Health when
/// Health access is on.
nonisolated struct StopWorkoutIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Workout"
    static let description = IntentDescription("Stops the workout that is running in WODrounds.")

    init() {}

    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        await WorkoutController.shared.stopFromOutside()
        #endif
        return .result()
    }
}
#endif
