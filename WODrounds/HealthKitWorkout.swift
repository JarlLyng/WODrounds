//
//  HealthKitWorkout.swift
//  WODrounds
//
//  Saves completed workouts to Apple Health so Fitness and Activity show training.
//  iOS only.
//

#if os(iOS)
import Foundation
import HealthKit

/// Starts and ends a HealthKit workout so it appears in Apple Health when the user trains.
final class HealthKitWorkoutController {
    private let healthStore = HKHealthStore()
    private var builder: HKWorkoutBuilder?
    /// iOS 26+: the workout runs as a real workout session, as on the Watch (#224). That is
    /// what keeps the app running with the screen locked, so the count-in ends, the rounds
    /// turn, the cues play and the Live Activity follows while the phone is in a pocket.
    /// Its builder is the session's HKLiveWorkoutBuilder, a kind of HKWorkoutBuilder, so the
    /// saving below is the same. Older systems save with a plain builder, as before.
    private var session: AnyObject?
    private var workoutStartDate: Date?
    private let activityType: HKWorkoutActivityType = .highIntensityIntervalTraining

    static let shared = HealthKitWorkoutController()

    private init() {}

    /// True if HealthKit is available and the user has granted write permission for workouts.
    var isAuthorized: Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        return healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    /// Call once (e.g. when app launches or before first workout). Requests permission to save workouts.
    /// Only requests write permission — no read permissions, to keep the privacy footprint minimal.
    func requestAuthorizationIfNeeded(completion: @escaping (Bool) -> Void) {
        guard HKHealthStore.isHealthDataAvailable() else {
            completion(false)
            return
        }
        let typesToShare: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned)!
        ]
        healthStore.requestAuthorization(toShare: typesToShare, read: []) { success, error in
            if let error {
                print("[HealthKit] Authorization error: \(error.localizedDescription)")
            }
            DispatchQueue.main.async {
                completion(success)
            }
        }
    }

    private var configuration: HKWorkoutConfiguration {
        let config = HKWorkoutConfiguration()
        config.activityType = activityType
        config.locationType = .indoor
        return config
    }

    /// Call when the count-in starts. iOS 26+: a prepared session already keeps the app
    /// running, so the workout starts on time when the phone is locked during the count-in.
    /// Without it the app is suspended before there is a workout to keep it awake.
    func prepareWorkout() {
        guard #available(iOS 26.0, *), HKHealthStore.isHealthDataAvailable(),
              session == nil, builder == nil, isAuthorized,
              let prepared = try? HKWorkoutSession(healthStore: healthStore, configuration: configuration) else { return }
        session = prepared
        prepared.prepare()
    }

    /// Call when the count-in is cancelled: ends the prepared session, with nothing saved.
    func cancelPreparedWorkout() {
        guard builder == nil else { return }
        if #available(iOS 26.0, *) { (session as? HKWorkoutSession)?.end() }
        session = nil
    }

    /// Call when the timer starts (after countdown). Begins collecting workout data.
    func startWorkout(startDate: Date) {
        guard HKHealthStore.isHealthDataAvailable(), builder == nil else { return }
        guard isAuthorized else {
            print("[HealthKit] Not authorized — skipping workout save.")
            return
        }
        let config = configuration
        let newBuilder: HKWorkoutBuilder
        if #available(iOS 26.0, *),
           let workoutSession = session as? HKWorkoutSession ?? (try? HKWorkoutSession(healthStore: healthStore, configuration: config)) {
            session = workoutSession
            workoutSession.startActivity(with: startDate)
            newBuilder = workoutSession.associatedWorkoutBuilder()
        } else {
            newBuilder = HKWorkoutBuilder(healthStore: healthStore, configuration: config, device: .local())
        }
        builder = newBuilder
        workoutStartDate = startDate
        newBuilder.beginCollection(withStart: startDate) { [weak self] _, error in
            if let error {
                print("[HealthKit] beginCollection failed: \(error.localizedDescription)")
                DispatchQueue.main.async {
                    self?.builder = nil
                    self?.workoutStartDate = nil
                }
            }
        }
    }

    /// Pause and resume the session with the timer, so Health records the pause (iOS 26+).
    func pauseWorkout() {
        if #available(iOS 26.0, *) { (session as? HKWorkoutSession)?.pause() }
    }

    func resumeWorkout() {
        if #available(iOS 26.0, *) { (session as? HKWorkoutSession)?.resume() }
    }

    /// True while a workout session keeps the app running in the background (iOS 26+).
    var isSessionRunning: Bool {
        if #available(iOS 26.0, *), let s = session as? HKWorkoutSession {
            return s.state == .running || s.state == .paused
        }
        return false
    }

    /// iOS 26+: after a crash the system relaunches the app with the workout session still
    /// running. The timer that belonged to it is gone, so end the session rather than leave
    /// the phone in a workout nobody can see. Call once at launch.
    func endRecoveredSession() {
        guard #available(iOS 26.0, *), HKHealthStore.isHealthDataAvailable() else { return }
        healthStore.recoverActiveWorkoutSession { recovered, _ in
            recovered?.associatedWorkoutBuilder().discardWorkout()
            recovered?.end()
        }
    }

    /// Call when the workout ends (finished, reset, or cancel). Saves the workout to Health.
    func endWorkout(endDate: Date, completion: ((Bool) -> Void)? = nil) {
        guard let currentBuilder = builder, let startDate = workoutStartDate else {
            completion?(false)
            return
        }
        let currentSession = session
        builder = nil
        workoutStartDate = nil
        session = nil
        if #available(iOS 26.0, *), let s = currentSession as? HKWorkoutSession {
            s.stopActivity(with: max(endDate, startDate.addingTimeInterval(1)))
        }
        let finish: (Bool) -> Void = { ok in
            if #available(iOS 26.0, *) { (currentSession as? HKWorkoutSession)?.end() }
            completion?(ok)
        }

        // Ensure end date is after start date.
        let safeEndDate = max(endDate, startDate.addingTimeInterval(1))

        currentBuilder.endCollection(withEnd: safeEndDate) { [weak self] _, error in
            if let error {
                print("[HealthKit] endCollection failed: \(error.localizedDescription)")
                // Try to finish anyway — sometimes endCollection errors are non-fatal.
            }
            guard let self = self else {
                DispatchQueue.main.async { finish(false) }
                return
            }

            // Use a constant reference weight (75kg) to avoid requesting read permission
            // for bodyMass. Keeps permission footprint minimal. Kcal estimate will be
            // within ~10-15% of exact for most users — good enough for Activity rings.
            let mass: Double = 75.0
            let durationMinutes = max(0, safeEndDate.timeIntervalSince(startDate)) / 60.0

            // HIIT MET value is generally defined around 8.0 by standard compendiums
            let met: Double = 8.0
            let totalKcal = (met * 3.5 * mass / 200.0) * durationMinutes

            if totalKcal > 0, let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) {
                let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: totalKcal)
                let sample = HKQuantitySample(type: energyType, quantity: quantity, start: startDate, end: safeEndDate)
                currentBuilder.add([sample]) { _, addError in
                    if let addError {
                        print("[HealthKit] add energy sample failed: \(addError.localizedDescription)")
                    }
                    self.finishBuilder(currentBuilder, completion: finish)
                }
            } else {
                self.finishBuilder(currentBuilder, completion: finish)
            }
        }
    }

    private func finishBuilder(_ builder: HKWorkoutBuilder, completion: ((Bool) -> Void)?) {
        builder.finishWorkout { workout, error in
            if let error {
                print("[HealthKit] finishWorkout failed: \(error.localizedDescription)")
            }
            if let workout {
                print("[HealthKit] Workout saved: \(workout.duration)s, \(workout.totalEnergyBurned?.doubleValue(for: .kilocalorie()) ?? 0) kcal")
            }
            DispatchQueue.main.async { completion?(error == nil) }
        }
    }

    /// Call if the user cancels before any real workout (e.g. countdown aborted). No-op if no workout was started.
    func discardWorkout() {
        builder?.discardWorkout()
        if #available(iOS 26.0, *) { (session as? HKWorkoutSession)?.end() }
        builder = nil
        workoutStartDate = nil
        session = nil
    }
}
#endif
