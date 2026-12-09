//
//  iOSContentView.swift
//  WODrounds
//
//  iOS / iPadOS content: timer UI, haptics, HealthKit triggers, sound cues.
//

#if os(iOS)
import SwiftUI
import StoreKit
import UIKit

// MARK: - Haptics (iOS only; no third-party)
enum Haptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    static func strong() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct ContentView: View {
    @ObservedObject private var workout = WorkoutController.shared
    @AppStorage("emomRounds") private var rounds: Int = 10
    @AppStorage("emomRoundLengthSeconds") private var emomRoundLengthSeconds: Int = 60
    @AppStorage("intervalsWorkSeconds") private var intervalsWork: Int = 30
    @AppStorage("intervalsRestSeconds") private var intervalsRest: Int = 15
    @AppStorage("intervalsRounds") private var intervalsRounds: Int = 8
    // For Time cap; 0 = "No cap" sentinel (see forTimeCapRange).
    @AppStorage("forTimeCapSeconds") private var forTimeCapSeconds: Int = 0

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1.0)) { timeline in
            GeometryReader { geo in
            iOSContent(
                workout: workout,
                rounds: $rounds,
                emomRoundLength: $emomRoundLengthSeconds,
                intervalsWork: $intervalsWork,
                intervalsRest: $intervalsRest,
                intervalsRounds: $intervalsRounds,
                forTimeCap: $forTimeCapSeconds,
                now: timeline.date,
                layoutSize: geo.size
            )
            }
        }
        .padding(DesignTokens.Spacing.md)
        .background(DesignTokens.Common.Background.app(scheme))
    }

    @Environment(\.colorScheme) private var scheme
}

private struct iOSContent: View {
    /// The workout itself, ticked by the controller even when this screen isn't drawn.
    @ObservedObject var workout: WorkoutController
    private var engine: WODTimerEngine { workout.engine }
    private var timerMode: TimerUIMode { workout.timerMode }
    private var countdownEndTime: Date? { workout.countdownEndTime }
    @Binding var rounds: Int
    @Binding var emomRoundLength: Int
    @Binding var intervalsWork: Int
    @Binding var intervalsRest: Int
    @Binding var intervalsRounds: Int
    @Binding var forTimeCap: Int
    let now: Date
    /// The space the app has. On iPhone Duo, in iPhone Mirroring and in iPad
    /// multitasking that can be any shape, so the layout is chosen from this,
    /// not from the device or its size classes.
    let layoutSize: CGSize
    @Environment(\.colorScheme) private var scheme

    @State private var showCancelConfirmation = false
    @State private var showAbout = false
    @State private var flashScreen = false
    @AppStorage("completedWorkoutCount") private var completedWorkoutCount: Int = 0
    /// Highest review threshold already asked at, so each one is asked once.
    @AppStorage("lastReviewRequestCount") private var lastReviewRequestCount: Int = 0
    @AppStorage("soundEnabled") private var soundEnabled: Bool = true
    @Environment(\.requestReview) private var requestReview

    // MARK: - Adapting to the space
    // Every size here follows from layoutSize. Width earns the larger scale (an
    // iPad, or iPhone Duo's inner display); height caps it, so a short window
    // shrinks the screen instead of pushing Start or Pause off it. On every
    // iPhone in portrait this comes out at 1.0 and on an iPad in portrait at 1.5,
    // as before.

    /// Two columns when the space is about as wide as it is tall, or wider:
    /// landscape, iPhone Duo's inner display, an iPad on its side. One tall
    /// column of steppers does not fit there at a readable size.
    private var isTwoColumn: Bool {
        layoutSize.width >= 560 && layoutSize.width > layoutSize.height * 0.9
    }
    private var fontScale: CGFloat {
        let byWidth = min(1.5, max(1.0, 1.0 + (layoutSize.width - 500) / 400))
        let byHeight = LayoutFit.largestScale(height: layoutSize.height, twoColumns: isTwoColumn)
        return max(0.7, min(byWidth, byHeight))
    }
    /// Width of the right-hand column of buttons and labels in two columns. The
    /// readout gets the rest.
    private var controlsColumnWidth: CGFloat {
        min(300 * fontScale, layoutSize.width * 0.35)
    }
    /// Spacing grows more slowly than type on a large display, and shrinks with
    /// it on a short one.
    private var spacingScale: CGFloat { fontScale < 1 ? fontScale : 1.0 + (fontScale - 1.0) * 0.6 }
    /// Max content width when wide keeps stepper +/- buttons within reach. nil = unconstrained.
    private var maxContentWidth: CGFloat? { isTwoColumn ? nil : (fontScale > 1.0 ? 600 : nil) }

    private var doneTheme: DoneViewTheme {
        DoneViewTheme(
            checkmarkSize: 64 * fontScale,
            titleSize: DesignTokens.Typography.Size.xxl * fontScale,
            bodySize: DesignTokens.Typography.Size.base * fontScale,
            verticalSpacing: DesignTokens.Spacing.xxl * spacingScale
        )
    }
    private var stepperTheme: StepperTheme {
        StepperTheme(
            labelFontSize: DesignTokens.Typography.Size.sm * fontScale,
            valueFontSize: DesignTokens.Typography.Numeral.md.size * fontScale,
            buttonSize: DesignTokens.Spacing.xxxl * 2 * spacingScale,
            cornerRadius: DesignTokens.Radius.md,
            stackSpacing: DesignTokens.Spacing.lg * spacingScale,
            verticalPadding: DesignTokens.Spacing.sm
        )
    }
    private var primaryTheme: PrimaryButtonTheme {
        PrimaryButtonTheme(
            titleSize: DesignTokens.Typography.Size.xxl * fontScale,
            verticalPadding: DesignTokens.Spacing.md * spacingScale,
            horizontalPadding: DesignTokens.Spacing.xl,
            cornerRadius: DesignTokens.Radius.md
        )
    }
    private var cancelTheme: CancelButtonTheme {
        CancelButtonTheme(
            titleSize: DesignTokens.Typography.Size.lg * fontScale,
            verticalPadding: DesignTokens.Spacing.sm * spacingScale,
            horizontalPadding: DesignTokens.Spacing.xl,
            cornerRadius: DesignTokens.Radius.sm
        )
    }
    private var modeSwitchTheme: ModeSwitchTheme {
        ModeSwitchTheme(
            fontSize: DesignTokens.Typography.Size.base * fontScale,
            horizontalPadding: DesignTokens.Spacing.md * spacingScale,
            verticalPadding: DesignTokens.Spacing.sm,
            spacing: DesignTokens.Spacing.sm,
            cornerRadius: DesignTokens.Radius.sm,
            useCardStyle: false
        )
    }

    var body: some View {
        let snapshot = engine.snapshot(now: now)
        let totalRounds = engine.rounds

        ZStack(alignment: .topTrailing) {
            // Wrap in HStack with spacers so iPad gets centered max-600pt content
            // while iPhone uses full width (maxContentWidth = nil → no constraint).
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                if isTwoColumn {
                    twoColumnLayout(snapshot: snapshot, totalRounds: totalRounds)
                } else {
                    mainVStack(snapshot: snapshot, totalRounds: totalRounds)
                        .frame(maxWidth: maxContentWidth)
                }
                Spacer(minLength: 0)
            }
            topRightControls
        }
        .padding(DesignTokens.Spacing.md)
        .overlay { flashOverlay }
        .overlay { countdownOverlay }
        .onChange(of: engine.state) { newState in
            applyIdleTimer(newState)
            // The haptic, the sound, Health and the count are the controller's (#224).
            if newState == .finished {
                completedWorkoutCount += 1
                if let threshold = ReviewPrompt.thresholdToAsk(completed: completedWorkoutCount,
                                                               lastAsked: lastReviewRequestCount) {
                    lastReviewRequestCount = threshold
                    // Delay so the Done screen is visible before the system dialog appears.
                    DispatchQueue.main.asyncAfter(deadline: .now() + ReviewPrompt.delay) {
                        requestReview()
                    }
                }
            }
        }
        // A new EMOM round or an Intervals work/rest change: the controller has played the
        // cue and the tap, the screen flashes.
        .onChange(of: workout.roundChange) { _ in triggerFlash() }
        .onAppear {
            applyIdleTimer(engine.state)
            // Setup values persist now, so rebuild the engine from them: initialEngine()
            // only guesses, and Start would otherwise run numbers the screen never showed.
            syncEngineIfIdle(engine.state)
        }
        .onOpenURL { url in
            // A link picks a mode on the setup screen and nothing else (#208). During the
            // count-in, a workout or the Done screen it only brings the app forward.
            guard let mode = deepLinkTimerMode(url), engine.state == .idle, countdownEndTime == nil else { return }
            workout.select(mode)
        }
        .sheet(isPresented: $showAbout) { AboutView() }
        .confirmationDialog("Cancel workout?", isPresented: $showCancelConfirmation, titleVisibility: .visible) {
            cancelConfirmationContent
        } message: {
            Text("You'll return to setup. Current progress will be lost.")
        }
    }

    @ViewBuilder
    private func mainVStack(snapshot: WODTimerEngineSnapshot, totalRounds: Int) -> some View {
        VStack(spacing: DesignTokens.Spacing.xxxl * spacingScale) {
            if snapshot.state == .idle {
                idleHeaderView
            }

            Spacer()

            if snapshot.state == .finished {
                SharedDoneView(totalRounds: totalRounds, theme: doneTheme,
                               finishedTime: timerMode == .forTime ? snapshot.elapsedTime : nil)
                    .transition(.opacity)
            } else if snapshot.state == .running || snapshot.state == .paused {
                activeTimerView(snapshot: snapshot, totalRounds: totalRounds)
            }

            Spacer()

            if snapshot.state == .idle {
                idleSettingsView(state: snapshot.state)
            }

            Spacer()

            controlsStack(snapshot: snapshot)
                .padding(.horizontal, DesignTokens.Spacing.lg)
                .padding(.bottom, DesignTokens.Spacing.xxl * spacingScale)
        }
        .animation(.easeInOut(duration: 0.25), value: snapshot.state)
        .animation(.easeInOut(duration: 0.25), value: timerMode)
    }

    private func controlsStack(snapshot: WODTimerEngineSnapshot) -> some View {
        VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
            iosPrimaryButton(snapshot: snapshot, now: now)
            if snapshot.state == .running || snapshot.state == .paused {
                SharedCancelButton(action: { showCancelConfirmation = true }, theme: cancelTheme)
                Text("Open WODrounds on your Apple Watch to see this workout.")
                    .font(.system(size: DesignTokens.Typography.Size.xs * fontScale, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                    .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    .multilineTextAlignment(.center)
                    // Two lines, always: with the Intervals ring the stack is tight, and
                    // the note was cut to "…to see…" on a 6.3-inch phone.
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal)
            }
        }
    }

    /// Side by side. While setting up, the mode switch runs across the top with the
    /// steppers below it and Start beside them. While the timer runs, the readout
    /// takes everything left of the buttons, so on a large display the digits grow
    /// with it rather than stopping at the iPad size.
    @ViewBuilder
    private func twoColumnLayout(snapshot: WODTimerEngineSnapshot, totalRounds: Int) -> some View {
        let gap = DesignTokens.Spacing.xxl * spacingScale
        Group {
            switch snapshot.state {
            case .idle:
                // Header and Start on the left, the steppers on the right.
                HStack(spacing: gap) {
                    VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
                        idleHeaderView
                        Spacer(minLength: 0)
                        iosPrimaryButton(snapshot: snapshot, now: now)
                    }
                    .frame(maxWidth: .infinity)
                    idleSettingsView(state: snapshot.state)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.bottom, DesignTokens.Spacing.lg * spacingScale)
            case .running, .paused:
                HStack(spacing: gap) {
                    GeometryReader { geo in
                        readout(snapshot: snapshot, diameter: min(geo.size.width, geo.size.height), fill: true)
                            .frame(width: geo.size.width, height: geo.size.height)
                    }
                    VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
                        Spacer(minLength: 0)
                        phaseLabel(snapshot: snapshot)
                        progressLabels(snapshot: snapshot, totalRounds: totalRounds)
                        Spacer(minLength: 0)
                        controlsStack(snapshot: snapshot)
                    }
                    .frame(width: controlsColumnWidth)
                    // The sound and info buttons sit over the top of this column.
                    .padding(.top, 44)
                    .padding(.bottom, DesignTokens.Spacing.lg * spacingScale)
                }
            case .finished:
                HStack(spacing: gap) {
                    SharedDoneView(totalRounds: totalRounds, theme: doneTheme,
                                   finishedTime: timerMode == .forTime ? snapshot.elapsedTime : nil)
                        .frame(maxWidth: .infinity)
                        .transition(.opacity)
                    controlsStack(snapshot: snapshot)
                        .frame(width: controlsColumnWidth)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.25), value: snapshot.state)
        .animation(.easeInOut(duration: 0.25), value: timerMode)
    }

    private var idleHeaderView: some View {
        // Top inset clears the pinned top-right controls (44pt touch targets):
        // with three mode segments the switch now reaches the right edge, so
        // "For Time" would sit under the info icon without this.
        VStack(spacing: DesignTokens.Spacing.md * spacingScale) {
            SharedModeSwitch(timerMode: $workout.timerMode, onModeChange: { syncEngineIfIdle(engine.state) }, theme: modeSwitchTheme,
                             stacksWhenNarrow: isTwoColumn)
            Text(LocalizedStringKey(modeHelpText))
                .font(.system(size: DesignTokens.Typography.Size.sm * fontScale, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                .multilineTextAlignment(.center)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, DesignTokens.Spacing.xl)
        }
        .padding(.top, 44)
    }

    private func activeTimerView(snapshot: WODTimerEngineSnapshot, totalRounds: Int) -> some View {
        VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
            phaseLabel(snapshot: snapshot)
            readout(snapshot: snapshot, diameter: min(DesignTokens.Typography.Numeral.lg.size * fontScale * 4.0,
                                                      layoutSize.width - DesignTokens.Spacing.md * 2))
                .frame(maxWidth: .infinity)
            progressLabels(snapshot: snapshot, totalRounds: totalRounds)
        }
        .transition(.opacity)
    }

    // For Time counts up (floored so the shown time never runs ahead);
    // EMOM and Intervals both show the countdown of the current phase, so the
    // big readout always answers "how long until this changes". The whole-workout
    // countdown is secondary context below.
    @ViewBuilder
    private func phaseLabel(snapshot: WODTimerEngineSnapshot) -> some View {
        if timerMode == .intervals {
            Text(snapshot.currentPhase == .work ? "Work" : "Rest")
                .font(.system(size: DesignTokens.Typography.Size.lg * fontScale, weight: DesignTokens.Typography.Weight.bold, design: .monospaced))
                .foregroundStyle(DesignTokens.Common.Text.secondary(scheme))
        }
    }

    /// The digits, and the Intervals ring around them. The digits are a quarter of
    /// the ring's diameter, so the two always scale together. With `fill`, and no
    /// ring to stay inside, EMOM and For Time digits take most of the width.
    private func readout(snapshot: WODTimerEngineSnapshot, diameter: CGFloat, fill: Bool = false) -> some View {
        ZStack {
            // Intervals only for now. EMOM counts a phase too, but its screen is the
            // App Store hero and stays as it is until the ring has proved itself here.
            if timerMode == .intervals {
                SharedPhaseRing(
                    remaining: activeDisplayTime(snapshot: snapshot),
                    duration: sharedPhaseDuration(mode: engine.mode, phase: snapshot.currentPhase),
                    tint: snapshot.currentPhase == .work
                        ? DesignTokens.Common.primary(scheme)
                        : DesignTokens.Common.Text.secondary(scheme),
                    track: DesignTokens.Common.Text.tertiary(scheme).opacity(0.25),
                    diameter: diameter,
                    lineWidth: 6 * max(1, diameter / 320)
                )
            }
            Text(sharedTimeString(from: activeDisplayTime(snapshot: snapshot)))
                .font(.system(size: (fill && timerMode != .intervals) ? diameter / 3.2 : diameter / 4.0,
                              weight: DesignTokens.Typography.Weight.bold, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .foregroundStyle(DesignTokens.Common.Text.primary(scheme))
        }
    }

    /// The round line and its context. Each stays on one line and shrinks to fit
    /// instead: in two columns the right-hand column is narrower than "Round 3 / 8
    /// Rounds" at full size on a phone on its side, which wrapped it on iPhone Duo's
    /// inner display and truncated it on the outer one (#157).
    @ViewBuilder
    private func progressLabels(snapshot: WODTimerEngineSnapshot, totalRounds: Int) -> some View {
        if timerMode == .forTime {
            // No rounds in For Time; show the cap as context when one is set.
            if let cap = engine.forTimeCapSeconds {
                Text("Cap \(sharedFormatEmomLength(cap))")
                    .font(.system(size: DesignTokens.Typography.Size.lg * fontScale, weight: DesignTokens.Typography.Weight.semibold, design: .monospaced))
                    .foregroundStyle(DesignTokens.Common.Text.secondary(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        } else {
            Text(sharedRoundLabel(snapshot: snapshot, totalRounds: totalRounds))
                .font(.system(size: DesignTokens.Typography.Size.lg * fontScale, weight: DesignTokens.Typography.Weight.semibold, design: .monospaced))
                .foregroundStyle(DesignTokens.Common.Text.secondary(scheme))
                .lineLimit(1)
                .minimumScaleFactor(0.5)

            if timerMode == .intervals {
                Text(sharedTotalRemainingLabel(snapshot: snapshot))
                    .font(.system(size: DesignTokens.Typography.Size.sm * fontScale, weight: DesignTokens.Typography.Weight.semibold, design: .monospaced))
                    .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
        }
    }

    private func activeDisplayTime(snapshot: WODTimerEngineSnapshot) -> TimeInterval {
        switch timerMode {
        case .emom: return snapshot.remainingTimeInPhase
        case .intervals: return snapshot.remainingTimeInPhase
        case .forTime: return floor(snapshot.elapsedTime)
        }
    }

    private func idleSettingsView(state: WODTimerEngineState) -> some View {
        ZStack(alignment: .top) {
            VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
                SharedStepperView(value: $rounds, range: roundsRange, label: "Rounds", onChange: { syncEngineIfIdle(state) }, theme: stepperTheme, useLongPressRepeat: true)
                SharedStepperView(value: $emomRoundLength, range: emomLengthRange, step: 30, displayString: sharedFormatEmomLength(emomRoundLength), label: "Round length", onChange: { syncEngineIfIdle(state) }, theme: stepperTheme, useLongPressRepeat: true)
            }
                .opacity(timerMode == .emom ? 1 : 0)
                .allowsHitTesting(timerMode == .emom)
                .accessibilityHidden(timerMode != .emom)
            VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
                SharedStepperView(value: $intervalsWork, range: intervalsWorkRange, label: "Work (sec)", onChange: { syncEngineIfIdle(state) }, theme: stepperTheme, useLongPressRepeat: true)
                SharedStepperView(value: $intervalsRest, range: intervalsRestRange, label: "Rest (sec)", onChange: { syncEngineIfIdle(state) }, theme: stepperTheme, useLongPressRepeat: true)
                SharedStepperView(value: $intervalsRounds, range: intervalsRoundsRange, label: "Rounds", onChange: { syncEngineIfIdle(state) }, theme: stepperTheme, useLongPressRepeat: true)
            }
            .opacity(timerMode == .intervals ? 1 : 0)
            .allowsHitTesting(timerMode == .intervals)
            .accessibilityHidden(timerMode != .intervals)
            VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
                // Single stepper covers both "no cap" and the cap value: the 0
                // sentinel renders as "No cap" and steps to 0:30, 1:00, … 60:00.
                SharedStepperView(value: $forTimeCap, range: forTimeCapRange, step: forTimeCapStep, displayString: forTimeCapDisplay(forTimeCap), label: "Time cap", onChange: { syncEngineIfIdle(state) }, theme: stepperTheme, useLongPressRepeat: true)
            }
            .opacity(timerMode == .forTime ? 1 : 0)
            .allowsHitTesting(timerMode == .forTime)
            .accessibilityHidden(timerMode != .forTime)
        }
    }

    private var topRightControls: some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            soundToggleButton
            infoButton
        }
    }

    private var soundToggleButton: some View {
        Button {
            soundEnabled.toggle()
            // Brief haptic confirms the toggle was registered.
            Haptics.light()
        } label: {
            Image(systemName: soundEnabled ? "speaker.wave.2" : "speaker.slash")
                .font(.system(size: DesignTokens.Typography.Size.lg, weight: DesignTokens.Typography.Weight.regular))
                .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                .contentTransitionInterpolateCompat()
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(soundEnabled ? "Mute sound" : "Unmute sound")
    }

    private var infoButton: some View {
        Button {
            showAbout = true
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: DesignTokens.Typography.Size.lg, weight: DesignTokens.Typography.Weight.regular))
                .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("About")
    }

    private var flashOverlay: some View {
        DesignTokens.Common.Text.primary(scheme)
            .ignoresSafeArea()
            .opacity(flashScreen ? 0.85 : 0)
            .animation(.easeInOut(duration: 0.35), value: flashScreen)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var countdownOverlay: some View {
        if let end = countdownEndTime {
            let remaining = max(0, Int(ceil(end.timeIntervalSince(now))))
            if remaining > 0 {
                VStack(spacing: DesignTokens.Spacing.lg * spacingScale) {
                    Text("Get ready")
                        .font(.system(size: DesignTokens.Typography.Size.lg * fontScale, weight: DesignTokens.Typography.Weight.semibold, design: .monospaced))
                        .foregroundStyle(DesignTokens.Common.Text.secondary(scheme))
                    Text("\(remaining)")
                        .font(.system(size: DesignTokens.Typography.Numeral.lg.size * fontScale, weight: DesignTokens.Typography.Weight.bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(DesignTokens.Common.Text.primary(scheme))
                    SharedCancelButton(action: { workout.cancelCountdown() }, theme: cancelTheme)
                    .frame(maxWidth: maxContentWidth)
                    .padding(.top, DesignTokens.Spacing.xl * spacingScale)
                    .padding(.horizontal, DesignTokens.Spacing.xxxl)
                    .accessibilityLabel("Cancel countdown")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(DesignTokens.Common.Background.app(scheme))
                .transition(.opacity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Countdown, \(remaining) seconds")
            }
        }
    }

    @ViewBuilder
    private var cancelConfirmationContent: some View {
        Button("Cancel workout", role: .destructive) { workout.cancel() }
        Button("Keep going", role: .cancel) {}
    }

    private func triggerFlash() {
        #if DEBUG
        // Site captures: the hero loop repeats every few seconds, and a full-screen
        // flash on every repeat would blink at the visitor.
        if SiteCapture.isActive { return }
        #endif
        flashScreen = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            flashScreen = false
        }
    }

    private func applyIdleTimer(_ state: WODTimerEngineState) {
        switch state {
        case .running, .paused:
            UIApplication.shared.isIdleTimerDisabled = true
        case .idle, .finished:
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var modeHelpText: String {
        switch timerMode {
        case .emom:
            return "Select the number of rounds, and length of each round."
        case .intervals:
            return "Set work time, rest time, and number of rounds."
        case .forTime:
            return "The clock counts up. Press Stop when you finish, or set an optional time cap."
        }
    }

    /// The steppers' onChange: the controller rebuilds the engine from the stored values.
    private func syncEngineIfIdle(_ state: WODTimerEngineState) {
        workout.syncEngineIfIdle()
    }

    private func iosPrimaryButton(snapshot: WODTimerEngineSnapshot, now: Date) -> some View {
        let (title, action): (String, () -> Void) = switch snapshot.state {
        case .idle:
            // Asks for Health access first, so the dialog comes before the count-in.
            ("Start", { workout.start() })
        case .running:
            // For Time: the clock runs until you stop it (a For Time WOD isn't
            // paused). Stop freezes the final time via finish(now:); Cancel below
            // still discards. Other modes keep Pause.
            timerMode == .forTime
                ? ("Stop", { workout.stop() })
                : ("Pause", { workout.pause() })
        case .paused: ("Resume", { workout.resume() })
        case .finished: ("Reset", { workout.reset() })
        }
        return SharedPrimaryButton(title: title, action: action, theme: primaryTheme)
            .animation(.easeInOut(duration: 0.2), value: snapshot.state)
    }
}

/// The largest scale at which the tallest screen, Intervals setup with three
/// steppers, fits a given height. The numbers are measured from renders of that
/// screen, not derived, so re-measure them if its layout changes.
enum LayoutFit {
    static func largestScale(height h: CGFloat, twoColumns: Bool) -> CGFloat {
        if twoColumns {
            // The column of three steppers sets the height.
            return (h - 60) / 330
        }
        // One column: 748 pt at 1.0. Above that, spacing grows at 0.6 of the
        // type, so 1.5 needs about 950 pt; below it, everything shrinks together
        // apart from about 180 pt of insets and paddings that do not.
        return h >= 748 ? 1.0 + (h - 748) / 404 : (h - 180) / 568
    }
}

// MARK: - About (iOS/iPadOS)

private struct AboutView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "WODrounds"
    }
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.xxl) {
            VStack(spacing: DesignTokens.Spacing.lg) {
                Text(appName)
                    .font(.system(size: DesignTokens.Typography.Size.xl, weight: DesignTokens.Typography.Weight.bold, design: .monospaced))
                    .foregroundStyle(DesignTokens.Common.Text.primary(scheme))
                Text("Version \(version) (\(build))")
                    .font(.system(size: DesignTokens.Typography.Size.sm, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                    .foregroundStyle(DesignTokens.Common.Text.secondary(scheme))
            }
            .padding(.top, DesignTokens.Spacing.xxl)

            Text(String(localized: "No analytics or tracking. Only crash reports are sent to help fix bugs."))
                .font(.system(size: DesignTokens.Typography.Size.base, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                .foregroundStyle(DesignTokens.Common.Text.secondary(scheme))
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            // Centered to match the rest of the About screen. A leading-aligned
            // VStack shrinks to its content and then centers as a narrow block,
            // which read as "pushed toward the middle".
            VStack(spacing: DesignTokens.Spacing.sm) {
                if let url = feedbackMailURL() {
                    Link(destination: url) {
                        Text("Send feedback")
                            .font(.system(size: DesignTokens.Typography.Size.sm, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                            .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    }
                }
                if let url = URL(string: "https://wodrounds.iamjarl.com/support") {
                    Link(destination: url) {
                        Text("Support")
                            .font(.system(size: DesignTokens.Typography.Size.sm, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                            .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    }
                }
                if let url = URL(string: "https://wodrounds.iamjarl.com/privacy") {
                    Link(destination: url) {
                        Text("Privacy Policy")
                            .font(.system(size: DesignTokens.Typography.Size.sm, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                            .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    }
                }

                Text("Also from IAMJARL")
                    .font(.system(size: DesignTokens.Typography.Size.xs, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                    .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    .padding(.top, DesignTokens.Spacing.lg)
                if let url = URL(string: "https://apps.apple.com/app/id6760627760") {
                    Link(destination: url) {
                        Text("Anvil Workout: strength log")
                            .font(.system(size: DesignTokens.Typography.Size.sm, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                            .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    }
                }
                if let url = URL(string: "https://apps.apple.com/app/id6781303837") {
                    Link(destination: url) {
                        Text("Walkful: daily walking")
                            .font(.system(size: DesignTokens.Typography.Size.sm, weight: DesignTokens.Typography.Weight.regular, design: .monospaced))
                            .foregroundStyle(DesignTokens.Common.Text.tertiary(scheme))
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal)

            Spacer()

            Button("Done") {
                dismiss()
            }
            .font(.system(size: DesignTokens.Typography.Size.base, weight: DesignTokens.Typography.Weight.semibold, design: .monospaced))
            .foregroundStyle(DesignTokens.Palette.onPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, DesignTokens.Spacing.md)
            .padding(.horizontal, DesignTokens.Spacing.xl)
            .background(DesignTokens.Common.primary(scheme))
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.md))
            .buttonStyle(.plain)
            .padding(.horizontal, DesignTokens.Spacing.lg)
            .padding(.bottom, DesignTokens.Spacing.xxl)
        }
        .background(DesignTokens.Common.Background.app(scheme))
    }
}

// MARK: - Previews

#Preview {
    ContentView()
}
#endif
