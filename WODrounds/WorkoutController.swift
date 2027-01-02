//
//  WorkoutController.swift
//  WODrounds
//
//  The one workout on iPhone and iPad, outside any view (#224). The screen, Siri and the
//  Live Activity's buttons all act on this, so a workout started from Siri is the same
//  workout the screen shows, and Pause on the Lock Screen pauses it.
//
//  It owns what has to keep happening when the screen is not drawing: the 10-second
//  count-in, the engine's tick, the round and phase cues, haptics, the Health workout, the
//  Watch sync and the two telemetry counts. The screen keeps what is only about the screen:
//  layout, the white flash, the keep-awake setting and the review prompt.
//

#if os(iOS)
import Combine
import Foundation

@MainActor
final class WorkoutController: ObservableObject {
    static let shared = WorkoutController()

    @Published var timerMode: TimerUIMode = initialTimerMode()
    @Published private(set) var engine: WODTimerEngine = initialEngine()
    /// When the 10-second count-in ends, while it runs.
    @Published private(set) var countdownEndTime: Date? = {
        #if DEBUG
        return SiteCapture.countInEnd
        #else
        return nil
        #endif
    }()
    /// Moves on each new EMOM round and each Intervals work/rest change, for the screen's
    /// white flash.
    @Published private(set) var roundChange = 0

    /// Seconds in the count-in.
    static let countInSeconds: TimeInterval = 10

    private var ticker: Timer?

    // Which cues have fired, so each fires once (they were the screen's @State before #224).
    private var lastHapticRound = 0
    private var lastHapticPhase: WODTimerPhase?
    // Intervals changes phase twice a round: the rounds-left cue is said once per round.
    private var lastRoundsRemainingRound = 0
    private var lastHalfwayRound: Int?
    private var lastHalfwayPhase: WODTimerPhase?
    private var lastTenSecondsRound: Int?
    private var lastTenSecondsPhase: WODTimerPhase?
    private var lastBeepSecond = -1
    private var lastBeepRound: Int?
    private var lastBeepPhase: WODTimerPhase?

    private init() {
        if countdownEndTime != nil || isRunningOrPaused { startTicker() }
    }

    var isRunningOrPaused: Bool { engine.state == .running || engine.state == .paused }
    /// From Start until Done or Cancel, the count-in included.
    var isActive: Bool { countdownEndTime != nil || isRunningOrPaused }

    // MARK: - Setup

    /// Rebuilds the engine from the stored setup values, while nothing runs. The values are
    /// the screen's @AppStorage keys, so a workout started from Siri runs the numbers the
    /// screen shows.
    func syncEngineIfIdle() {
        guard countdownEndTime == nil, engine.state == .idle || engine.state == .finished else { return }
        #if DEBUG
        if SiteCapture.isActive { return } // keep the captured moment, Done screen included
        #endif
        engine = Self.engineFromSetup(timerMode)
    }

    /// Picks a mode on the setup screen, as the mode switch and a deep link do.
    func select(_ mode: TimerUIMode) {
        guard countdownEndTime == nil, engine.state == .idle || engine.state == .finished else { return }
        timerMode = mode
        UserDefaults.standard.set(mode.rawValue, forKey: lastTimerModeKey)
        syncEngineIfIdle()
    }

    static func engineFromSetup(_ mode: TimerUIMode) -> WODTimerEngine {
        let d = UserDefaults.standard
        func value(_ key: String, _ fallback: Int) -> Int {
            d.object(forKey: key) == nil ? fallback : d.integer(forKey: key)
        }
        switch mode {
        case .emom:
            return WODTimerEngine(emomRounds: value("emomRounds", 10),
                                  secondsPerRound: value("emomRoundLengthSeconds", 60))
        case .intervals:
            return WODTimerEngine(workSeconds: value("intervalsWorkSeconds", 30),
                                  restSeconds: value("intervalsRestSeconds", 15),
                                  rounds: value("intervalsRounds", 8))
        case .forTime:
            return WODTimerEngine(forTimeCapSeconds: forTimeEngineCap(value("forTimeCapSeconds", 0)))
        }
    }

    // MARK: - Actions

    /// Start: asks for Health access first, so the dialog comes before the count-in, then
    /// counts in. Nothing happens if a workout is already on.
    func start() {
        guard !isActive else { return }
        if engine.state == .finished { reset(now: Date()) }
        syncEngineIfIdle()
        HealthKitWorkoutController.shared.requestAuthorizationIfNeeded { _ in
            Task { @MainActor in
                guard !self.isActive else { return }
                HealthKitWorkoutController.shared.prepareWorkout()
                self.countdownEndTime = Date().addingTimeInterval(Self.countInSeconds)
                self.startTicker()
            }
        }
    }

    func cancelCountdown() {
        defer { WorkoutLiveActivity.shared.refresh(self) }
        guard countdownEndTime != nil else { return }
        countdownEndTime = nil
        HealthKitWorkoutController.shared.cancelPreparedWorkout()
        Haptics.light()
        stopTickerIfIdle()
    }

    func pause(now: Date = Date()) {
        defer { WorkoutLiveActivity.shared.refresh(self) }
        guard engine.state == .running else { return }
        var e = engine
        e.pause(now: now)
        engine = e
        WODTimerSync.write(engine.syncPayload(now: now))
        HealthKitWorkoutController.shared.pauseWorkout()
    }

    func resume(now: Date = Date()) {
        defer { WorkoutLiveActivity.shared.refresh(self) }
        guard engine.state == .paused else { return }
        var e = engine
        e.resume(now: now)
        engine = e
        WODTimerSync.write(engine.syncPayload(now: now))
        HealthKitWorkoutController.shared.resumeWorkout()
    }

    /// For Time's Stop: freezes the final time and goes to Done.
    func stop(now: Date = Date()) {
        defer { WorkoutLiveActivity.shared.refresh(self) }
        guard isRunningOrPaused else { return }
        var e = engine
        e.finish(now: now)
        engine = e
        WODTimerSync.write(engine.syncPayload(now: now))
        finished()
    }

    // MARK: - From outside the screen (Siri, Shortcuts, the Live Activity)

    /// Pause from Siri or the Lock Screen. For Time has no pause, as on the screen.
    func pauseFromOutside() {
        guard timerMode != .forTime else { return }
        pause()
    }

    /// Stop from Siri or the Lock Screen: For Time records its time, as Stop does on the
    /// screen; EMOM and Intervals end, as Cancel does; a count-in is called off.
    func stopFromOutside() {
        if countdownEndTime != nil { cancelCountdown(); return }
        if timerMode == .forTime { stop() } else { cancel() }
    }

    /// Start a mode from Siri, Shortcuts or the Action button, with its stored values.
    /// Only from setup or Done: a workout that is on is left alone.
    func start(_ mode: TimerUIMode) {
        guard !isActive else { return }
        if engine.state == .finished { reset() }
        select(mode)
        start()
    }

    /// Cancel: back to setup, the progress dropped. A count-in is just called off.
    func cancel(now: Date = Date()) {
        defer { WorkoutLiveActivity.shared.refresh(self) }
        if countdownEndTime != nil { cancelCountdown(); return }
        guard isRunningOrPaused else { return }
        let endDate = engine.effectiveWorkoutEndDate(now: now) ?? now
        var e = engine
        e.reset()
        engine = e
        WODTimerSync.write(engine.syncPayload(now: now))
        HealthKitWorkoutController.shared.endWorkout(endDate: endDate)
        resetCueState()
        stopTickerIfIdle()
    }

    /// Reset, from the Done screen.
    func reset(now: Date = Date()) {
        defer { WorkoutLiveActivity.shared.refresh(self) }
        guard engine.state == .finished else { return }
        let endDate = engine.effectiveWorkoutEndDate(now: now) ?? now
        var e = engine
        e.reset()
        engine = e
        WODTimerSync.write(engine.syncPayload(now: now))
        HealthKitWorkoutController.shared.endWorkout(endDate: endDate)
        syncEngineIfIdle()
    }

    // MARK: - The tick

    private func startTicker() {
        guard ticker == nil else { return }
        // A quarter second, so a cue lands within its half-second window. Common mode, so
        // it keeps running while a stepper or a scroll holds the run loop.
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick(now: Date()) }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
        tick(now: Date())
    }

    private func stopTickerIfIdle() {
        guard !isActive else { return }
        ticker?.invalidate()
        ticker = nil
    }

    func tick(now: Date) {
        defer { WorkoutLiveActivity.shared.refresh(self, now: now) }
        if let end = countdownEndTime, now >= end {
            countInEnded(at: end)
        }
        guard engine.state == .running else { return }
        var e = engine
        e.tick(now: now)
        engine = e
        WODTimerSync.write(engine.syncPayload(now: now))
        if engine.state == .finished {
            finished()
            return
        }
        roundAndPhaseCues(now: now)
        inRoundCues(now: now)
    }

    private func countInEnded(at end: Date) {
        Haptics.light()
        lastHapticRound = 1
        lastHapticPhase = .work
        var e = engine
        e.start(now: end) // the workout starts when the count-in ends, not when that was noticed
        engine = e
        countdownEndTime = nil
        WODTimerSync.write(engine.syncPayload(now: end))
        HealthKitWorkoutController.shared.startWorkout(startDate: end)
        WorkoutSoundManager.playGetReadyStart()
        Telemetry.workoutStarted(timerMode)
    }

    private func finished() {
        Haptics.strong()
        Telemetry.workoutFinished(timerMode)
        HealthKitWorkoutController.shared.endWorkout(endDate: engine.effectiveWorkoutEndDate(now: Date()) ?? Date())
        WorkoutSoundManager.playYouDidIt()
        resetCueState()
        stopTickerIfIdle()
    }

    private func resetCueState() {
        lastHapticRound = 0
        lastHapticPhase = nil
        lastRoundsRemainingRound = 0
        lastHalfwayRound = nil
        lastHalfwayPhase = nil
        lastTenSecondsRound = nil
        lastTenSecondsPhase = nil
        lastBeepSecond = -1
        lastBeepRound = nil
        lastBeepPhase = nil
    }

    /// A new EMOM round: a light tap and the rounds-left cue. A work/rest change in
    /// Intervals: a medium tap, and the rounds-left cue once per round.
    private func roundAndPhaseCues(now: Date) {
        let snapshot = engine.snapshot(now: now)
        switch timerMode {
        case .emom where snapshot.currentRound > lastHapticRound:
            Haptics.light()
            lastHapticRound = snapshot.currentRound
            roundChange += 1
            WorkoutSoundManager.checkRoundsRemaining(currentRound: snapshot.currentRound, totalRounds: engine.rounds)
        case .intervals where snapshot.currentPhase != lastHapticPhase:
            Haptics.medium()
            lastHapticPhase = snapshot.currentPhase
            roundChange += 1
            if snapshot.currentRound != lastRoundsRemainingRound {
                lastRoundsRemainingRound = snapshot.currentRound
                WorkoutSoundManager.checkRoundsRemaining(currentRound: snapshot.currentRound, totalRounds: engine.rounds)
            }
        default:
            break
        }
    }

    /// In-round audio cues while a phase runs, each at most once per (round, phase):
    /// "halfway" at half a phase longer than 40 s, "ten seconds" in a phase longer than
    /// 15 s, and a beep at 3, 2 and 1. For Time has none.
    private func inRoundCues(now: Date) {
        if case .forTime = engine.mode { return }
        let snapshot = engine.snapshot(now: now)
        let remaining = snapshot.remainingTimeInPhase
        let round = snapshot.currentRound
        let phase = snapshot.currentPhase
        let phaseDuration = sharedPhaseDuration(mode: engine.mode, phase: phase)

        if phaseDuration > 40 {
            let halfTime = phaseDuration / 2
            if remaining >= halfTime - 0.5, remaining <= halfTime + 0.5,
               !(lastHalfwayRound == round && lastHalfwayPhase == phase) {
                lastHalfwayRound = round
                lastHalfwayPhase = phase
                WorkoutSoundManager.speakHalfway()
            }
        }
        if phaseDuration > 15, remaining >= 9.5, remaining <= 10.5,
           !(lastTenSecondsRound == round && lastTenSecondsPhase == phase) {
            lastTenSecondsRound = round
            lastTenSecondsPhase = phase
            WorkoutSoundManager.speakTenSecondsLeft()
        }
        let secInt = Int(remaining.rounded())
        if (1...3).contains(secInt),
           !(lastBeepSecond == secInt && lastBeepRound == round && lastBeepPhase == phase) {
            lastBeepSecond = secInt
            lastBeepRound = round
            lastBeepPhase = phase
            WorkoutSoundManager.playCountdownBeep()
        }
    }
}
#endif
