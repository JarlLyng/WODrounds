//
//  WorkoutLiveActivityWidget.swift
//  WODrounds Live (widget extension)
//
//  How the running workout looks outside the app (#224). The digits are the system's own
//  timer text, counted from the dates the app sends, so they keep time without the app.
//  The look follows the app's running screen: black, white monospaced digits, the lime
//  accent for work, Pause and Stop as in the app.
//

import ActivityKit
import IAMJARLDesignTokens
import AppIntents
import SwiftUI
import WidgetKit

private typealias State = WorkoutActivityAttributes.ContentState

struct WorkoutLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        let config = ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(DesignTokens.Common.Background.app(.dark))
                .activitySystemActionForegroundColor(DesignTokens.Common.Text.primary(.dark))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PhaseLine(context: context)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Digits(context: context, size: 30)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedBottom(context: context)
                }
            } compactLeading: {
                CompactLabel(context: context)
            } compactTrailing: {
                Digits(context: context, size: 15)
                    .frame(maxWidth: 52)
            } minimal: {
                Digits(context: context, size: 12)
                    .frame(maxWidth: 40)
            }
            .keylineTint(DesignTokens.Common.primary(.dark))
            .widgetURL(URL(string: "wodrounds://open"))
        }
        if #available(iOS 18.0, *) {
            // A paired Apple Watch shows it in the Smart Stack.
            return config.supplementalActivityFamilies([.small])
        }
        return config
    }
}

// MARK: - Parts

/// The time: counting (count-in, phase, For Time), or frozen (paused, done). Once the
/// state is stale, so the app has not said which round it is, the whole workout's time.
private struct Digits: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>
    let size: CGFloat

    var body: some View {
        let s = context.state
        Group {
            if context.isStale, s.status == .running || s.status == .countIn, let whole = s.workoutRange {
                Text(timerInterval: whole, countsDown: true)
            } else if let range = s.timerRange, s.status == .running || s.status == .countIn {
                Text(timerInterval: range, countsDown: context.attributes.mode != .forTime || s.status == .countIn)
            } else {
                // In the system timer text's own format, so a pause doesn't change the look.
                Text(Duration.seconds(s.frozenSeconds ?? 0), format: .time(pattern: .minuteSecond))
            }
        }
        .font(.system(size: size, weight: .bold, design: .monospaced))
        .monospacedDigit()
        .multilineTextAlignment(.trailing)
        .foregroundStyle(DesignTokens.Common.Text.primary(.dark))
    }
}

/// "Work · Round 3 / 8", "EMOM · Round 2 / 12", "For Time · Cap 20:00", "Get ready",
/// "Paused", "Done".
private struct PhaseLine: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        let s = context.state
        let a = context.attributes
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(titleColor)
            // For Time without a cap has nothing to add to its title.
            if detail != title {
                Text(detail)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DesignTokens.Common.Text.secondary(.dark))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
        .id("\(s.status)-\(s.round)-\(s.isWork)-\(a.mode)")
    }

    private var title: String {
        let s = context.state
        if context.isStale, s.status == .running || s.status == .countIn { return String(localized: "Time left") }
        switch s.status {
        case .countIn: return String(localized: "Get ready")
        case .paused: return String(localized: "Paused")
        case .finished: return String(localized: "Done")
        case .running:
            switch context.attributes.mode {
            case .emom: return "EMOM"
            case .forTime: return "For Time"
            case .intervals: return s.isWork ? String(localized: "Work") : String(localized: "Rest")
            }
        }
    }

    private var titleColor: Color {
        let s = context.state
        if s.status == .running, context.attributes.mode != .intervals || s.isWork {
            return DesignTokens.Common.primary(.dark)
        }
        return DesignTokens.Common.Text.primary(.dark)
    }

    private var detail: String {
        let s = context.state
        let a = context.attributes
        switch a.mode {
        case .forTime:
            if s.status == .finished {
                return String(localized: "Finished in \(State.clock(s.frozenSeconds ?? 0))")
            }
            if let cap = a.capSeconds { return String(localized: "Cap \(State.clock(cap))") }
            return "For Time"
        case .emom, .intervals:
            if s.status == .finished {
                return String(localized: "Round \(a.totalRounds) / \(a.totalRounds) Rounds")
            }
            if context.isStale, s.status == .running || s.status == .countIn {
                return a.mode == .emom ? "EMOM" : String(localized: "Intervals")
            }
            return String(localized: "Round \(max(1, s.round)) / \(a.totalRounds) Rounds")
        }
    }
}

/// The Dynamic Island's compact leading side: the round, or what is happening.
private struct CompactLabel: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        let s = context.state
        Group {
            switch s.status {
            case .countIn:
                Image(systemName: "timer")
            case .paused:
                Image(systemName: "pause.fill")
            case .finished:
                Image(systemName: "checkmark")
            case .running:
                if context.attributes.mode == .forTime || context.isStale {
                    Image(systemName: "timer")
                } else {
                    Text("R\(max(1, s.round))")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                }
            }
        }
        .foregroundStyle(s.status == .running && (context.attributes.mode != .intervals || s.isWork)
                         ? DesignTokens.Common.primary(.dark)
                         : DesignTokens.Common.Text.primary(.dark))
        .padding(.leading, 2)
    }
}

/// The phase's progress and the two buttons, under the expanded island.
private struct ExpandedBottom: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>
    @Environment(\.self) private var environment

    var body: some View {
        VStack(spacing: 8) {
            PhaseProgress(context: context)
            Controls(context: context, compact: limitedWidth)
        }
        .padding(.horizontal, 4)
    }

    /// iOS 27's narrower island (an iPhone on its side): the buttons drop their words. The
    /// property is in the iOS 27 SDK only (Xcode 27, Swift 6.4); GitHub's runner builds with
    /// Xcode 26, where the words just stay. Xcode Cloud, which builds the release, is on 27.
    private var limitedWidth: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { return environment.isDynamicIslandLimitedInWidth }
        #endif
        return false
    }
}

/// A bar that drains over the current phase, as the ring does in the app.
private struct PhaseProgress: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        let s = context.state
        if s.status == .running || s.status == .countIn,
           let range = (context.isStale ? s.workoutRange : s.timerRange),
           context.attributes.mode != .forTime || s.status == .countIn {
            ProgressView(timerInterval: range, countsDown: true) { EmptyView() } currentValueLabel: { EmptyView() }
                .progressViewStyle(.linear)
                .tint(s.isWork || s.status == .countIn
                      ? DesignTokens.Common.primary(.dark)
                      : DesignTokens.Common.Text.secondary(.dark))
                .labelsHidden()
        }
    }
}

/// Pause or Resume, and Stop. For Time has Stop only, as in the app.
private struct Controls: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>
    let compact: Bool

    var body: some View {
        let s = context.state
        if s.status == .running || s.status == .paused {
            HStack(spacing: 8) {
                if context.attributes.mode != .forTime {
                    if s.status == .paused {
                        control(ResumeWorkoutIntent(), String(localized: "Resume"), "play.fill", primary: true)
                    } else {
                        control(PauseWorkoutIntent(), String(localized: "Pause"), "pause.fill", primary: true)
                    }
                }
                control(StopWorkoutIntent(), String(localized: "Stop"), "stop.fill",
                        primary: context.attributes.mode == .forTime)
            }
        }
    }

    private func control(_ intent: some AppIntent, _ title: String, _ symbol: String, primary: Bool) -> some View {
        Button(intent: intent) {
            Group {
                if compact {
                    Image(systemName: symbol)
                } else {
                    Label(title, systemImage: symbol)
                }
            }
            .font(.system(size: 14, weight: .bold, design: .monospaced))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(primary ? DesignTokens.Common.primary(.dark) : DesignTokens.ColorToken.State.error)
        .foregroundStyle(primary ? DesignTokens.Palette.onPrimary : DesignTokens.ColorToken.State.onError)
        .accessibilityLabel(title)
    }
}

// MARK: - Lock Screen

private struct LockScreenView: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        if #available(iOS 18.0, *) {
            FamilyAwareLockScreen(context: context)
        } else {
            FullLockScreen(context: context)
        }
    }
}

/// iOS 18+: the same activity also shows in a paired Watch's Smart Stack (`.small`).
@available(iOS 18.0, *)
private struct FamilyAwareLockScreen: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>
    @Environment(\.activityFamily) private var family

    var body: some View {
        if family == .small {
            // The Watch's Smart Stack: the line and the time, no buttons.
            VStack(alignment: .leading, spacing: 2) {
                PhaseLine(context: context)
                Digits(context: context, size: 26)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(8)
        } else {
            FullLockScreen(context: context)
        }
    }
}

private struct FullLockScreen: View {
    let context: ActivityViewContext<WorkoutActivityAttributes>

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center) {
                PhaseLine(context: context)
                Spacer(minLength: 8)
                Digits(context: context, size: 40)
                    .frame(maxWidth: 170, alignment: .trailing)
            }
            PhaseProgress(context: context)
            Controls(context: context, compact: false)
        }
        .padding(16)
    }
}
