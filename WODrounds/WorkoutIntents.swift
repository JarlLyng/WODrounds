//
//  WorkoutIntents.swift
//  WODrounds
//
//  Starting a workout from Siri, Shortcuts, Spotlight and the Action button (#224). It
//  starts the chosen mode with the values last set in the app, through the same 10-second
//  count-in as the Start button. Pause, Resume and Stop are in LiveActivity/, shared with
//  the Live Activity's buttons. iPhone and iPad only.
//
//  Not the system's Clock schema: that domain must be adopted whole (alarms included), and
//  a round timer is not a clock timer. These are the app's own App Shortcuts.
//

#if os(iOS)
import AppIntents

/// The three modes, as Siri and Shortcuts name them. The raw values are a saved-shortcut
/// contract: never rename or reuse one.
nonisolated enum WorkoutModeAppEnum: String, AppEnum {
    case emom
    case intervals
    case forTime

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout Mode"
    static let caseDisplayRepresentations: [WorkoutModeAppEnum: DisplayRepresentation] = [
        .emom: "EMOM",
        .intervals: "Intervals",
        .forTime: "For Time",
    ]

    var timerMode: TimerUIMode {
        switch self {
        case .emom: .emom
        case .intervals: .intervals
        case .forTime: .forTime
        }
    }
}

nonisolated struct StartWorkoutIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Workout"
    static let description = IntentDescription("Starts EMOM, Intervals or For Time in WODrounds with the values you last set, after the 10-second count-in.")
    /// The count-in and the timer are on the screen, and the first start asks for Health.
    static let openAppWhenRun = true

    @Parameter(title: "Mode")
    var mode: WorkoutModeAppEnum

    static var parameterSummary: some ParameterSummary {
        Summary("Start \(\.$mode)")
    }

    init() {}

    init(mode: WorkoutModeAppEnum) {
        self.mode = mode
    }

    func perform() async throws -> some IntentResult {
        await WorkoutController.shared.start(mode.timerMode)
        return .result()
    }
}

nonisolated struct WODroundsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartWorkoutIntent(),
            phrases: [
                "Start \(\.$mode) in \(.applicationName)",
                "Start an \(\.$mode) in \(.applicationName)",
                "Start a \(\.$mode) workout in \(.applicationName)",
            ],
            shortTitle: "Start Workout",
            systemImageName: "timer"
        )
        AppShortcut(
            intent: PauseWorkoutIntent(),
            phrases: ["Pause \(.applicationName)", "Pause my workout in \(.applicationName)"],
            shortTitle: "Pause",
            systemImageName: "pause.fill"
        )
        AppShortcut(
            intent: ResumeWorkoutIntent(),
            phrases: ["Resume \(.applicationName)", "Resume my workout in \(.applicationName)"],
            shortTitle: "Resume",
            systemImageName: "play.fill"
        )
        AppShortcut(
            intent: StopWorkoutIntent(),
            phrases: ["Stop \(.applicationName)", "Stop my workout in \(.applicationName)"],
            shortTitle: "Stop",
            systemImageName: "stop.fill"
        )
    }
}
#endif
