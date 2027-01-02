//
//  WorkoutLiveActivity.swift
//  WODrounds
//
//  Starts, updates and ends the workout's Live Activity (#224) from WorkoutController.
//  A new state goes out only when something the Lock Screen shows changes (the count-in
//  ending, a new round or work/rest phase, a pause, the end); between those the system
//  counts the digits itself from the dates in the state.
//
//  When the app can't run with the screen locked (before iOS 26, or without Health access,
//  so no workout session), no update comes at the next round. The state's stale date then
//  passes and the Live Activity shows the time left in the whole workout, which the system
//  can still count, instead of a round that is over.
//

#if os(iOS)
import ActivityKit
import Foundation
import os

@MainActor
final class WorkoutLiveActivity {
    static let shared = WorkoutLiveActivity()

    private let log = Logger(subsystem: "com.iamjarl.WODrounds", category: "LiveActivity")
    private var activity: Activity<WorkoutActivityAttributes>?
    /// What the last update showed, to send only real changes.
    private var lastKey: String?

    private init() {}

    /// Call once at launch. If the app was closed during a workout, its Live Activity is
    /// still on the Lock Screen with no workout behind it.
    func endLeftovers() {
        for leftover in Activity<WorkoutActivityAttributes>.activities {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// Brings the Live Activity in line with the workout. Cheap when nothing changed, so
    /// the controller calls it on every tick.
    func refresh(_ w: WorkoutController, now: Date = Date()) {
        if !w.isActive && w.engine.state != .finished {
            end(immediately: true)
            return
        }
        let state = contentState(w, now: now)
        let key = "\(state.status)|\(state.round)|\(state.isWork)"
        guard key != lastKey else { return }
        lastKey = key

        let stale = staleDate(for: state)
        let content = ActivityContent(state: state, staleDate: stale)
        if state.status == .finished {
            if let activity {
                // The result stays a while on the Lock Screen, then goes.
                let a = activity
                Task { await a.end(content, dismissalPolicy: .after(now.addingTimeInterval(10 * 60))) }
            }
            activity = nil
            lastKey = nil
            return
        }
        if let activity {
            let a = activity
            Task { await a.update(content) }
        } else {
            guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                log.info("Live Activities are off for WODrounds")
                return
            }
            do {
                activity = try Activity.request(attributes: attributes(w), content: content, pushType: nil)
            } catch {
                log.error("Live Activity not started: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func end(immediately: Bool) {
        guard let activity else { lastKey = nil; return }
        let a = activity
        self.activity = nil
        lastKey = nil
        Task { await a.end(nil, dismissalPolicy: immediately ? .immediate : .default) }
    }

    private func attributes(_ w: WorkoutController) -> WorkoutActivityAttributes {
        switch w.engine.mode {
        case .emom(let minutes, _):
            return .init(mode: .emom, totalRounds: minutes, capSeconds: nil)
        case .intervals(_, _, let rounds):
            return .init(mode: .intervals, totalRounds: rounds, capSeconds: nil)
        case .forTime(let cap):
            return .init(mode: .forTime, totalRounds: 0, capSeconds: cap)
        }
    }

    private func contentState(_ w: WorkoutController, now: Date) -> WorkoutActivityAttributes.ContentState {
        if let end = w.countdownEndTime {
            // The workout's whole span is known now: it starts when the count-in ends. If no
            // update comes then (the app not running), the stale view counts this down.
            var started = w.engine
            started.start(now: end)
            let total = started.snapshot(now: end).remainingTime
            let whole: ClosedRange<Date>? = total > 0 ? end...end.addingTimeInterval(total) : nil
            return .init(status: .countIn, round: 1, isWork: true,
                         timerRange: end.addingTimeInterval(-WorkoutController.countInSeconds)...end,
                         frozenSeconds: nil, workoutRange: whole)
        }
        let e = w.engine
        let s = e.snapshot(now: now)
        let isForTime: Bool = { if case .forTime = e.mode { return true }; return false }()
        let isWork = s.currentPhase == .work

        switch s.state {
        case .running:
            if isForTime {
                let start = now.addingTimeInterval(-s.elapsedTime)
                let end = e.forTimeCapSeconds.map { start.addingTimeInterval(TimeInterval($0)) }
                    ?? start.addingTimeInterval(24 * 60 * 60)
                return .init(status: .running, round: 0, isWork: true, timerRange: start...end,
                             frozenSeconds: nil, workoutRange: nil)
            }
            let phaseEnd = now.addingTimeInterval(s.remainingTimeInPhase)
            let phaseStart = phaseEnd.addingTimeInterval(-sharedPhaseDuration(mode: e.mode, phase: s.currentPhase))
            let workoutEnd = now.addingTimeInterval(s.remainingTime)
            let workoutStart = now.addingTimeInterval(-s.elapsedTime)
            return .init(status: .running, round: s.currentRound, isWork: isWork,
                         timerRange: phaseStart...phaseEnd, frozenSeconds: nil,
                         workoutRange: workoutStart...max(workoutStart, workoutEnd))
        case .paused:
            let frozen = isForTime ? Int(floor(s.elapsedTime)) : Int(ceil(s.remainingTimeInPhase))
            return .init(status: .paused, round: s.currentRound, isWork: isWork, timerRange: nil,
                         frozenSeconds: frozen, workoutRange: nil)
        case .finished, .idle:
            let frozen = isForTime ? Int(floor(s.elapsedTime)) : 0
            return .init(status: .finished, round: e.rounds, isWork: true, timerRange: nil,
                         frozenSeconds: frozen, workoutRange: nil)
        }
    }

    /// EMOM and Intervals: the phase's end, a second over. Past it, without an update,
    /// the round shown is over.
    private func staleDate(for state: WorkoutActivityAttributes.ContentState) -> Date? {
        guard state.status == .running || state.status == .countIn,
              state.workoutRange != nil,
              let end = state.timerRange?.upperBound else { return nil }
        return end.addingTimeInterval(1)
    }
}
#endif
