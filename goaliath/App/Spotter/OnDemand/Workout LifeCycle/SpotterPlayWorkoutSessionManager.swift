//
//  SpotterPlayWorkoutSessionManager.swift
//  Goaliath Spotter On Demand
//
//  Created by Daudi Sagala on 8/12/26.
//
import Foundation
import Observation


@MainActor
@Observable
final class SpotterPlayWorkoutSessionManager {

    private let pedometer = SpotterPlayPedometerManager.shared
    private let voiceManager = SpotterPlayWorkoutVoiceManager.shared

    var workout: SpotterPlayWorkout
    var liveMessages: [SpotterPlayWorkoutLiveMessage] = []
    var reactionError: String?
    @ObservationIgnored private var reactionInFlight = false
    @ObservationIgnored let api: GoaliathAPIClient
    @ObservationIgnored let activityID: String
    @ObservationIgnored let sessionID: String
    @ObservationIgnored let hasOffering: Bool
    @ObservationIgnored let onExit: () -> Void

    init(workout: SpotterPlayWorkout, api: GoaliathAPIClient, activityID: String, sessionID: String, hasOffering: Bool, onExit: @escaping () -> Void) {
        self.workout = workout
        self.api = api
        self.activityID = activityID
        self.sessionID = sessionID
        self.hasOffering = hasOffering
        self.onExit = onExit
    }

    func exit() {
        if workout.status == .active { pauseWorkout() }
        SpotterPlayPedometerManager.shared.stopTracking()
        SpotterPlayWorkoutVoiceManager.shared.stop()
        SpotterPlayExerciseVideoCache.shared.removeAll()
        onExit()
    }

    func record(_ result: SpotterPlayExerciseSubmission) async throws -> SpotterWorkoutSession {
        let response: SpotterSessionEnvelope = try await api.request("v1/spotter/workout/\(activityID)/exercises", method: "POST", body: result)
        guard response.session.id == sessionID else { throw SpotterPlaySyncError.sessionChanged }
        return response.session
    }

    func finishOnServer() async throws {
        let response: SpotterBookingStatusEnvelope = try await api.request("v1/spotter/booking/\(activityID)/complete", method: "POST")
        guard response.session?.id == sessionID, response.session?.status == "completed" else { throw SpotterPlaySyncError.sessionChanged }
    }

    func refreshReactions() async {
        guard hasOffering else { return }
        do {
            let response: SpotterMessagesEnvelope = try await api.request("v1/spotter/workout/\(activityID)/reactions")
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            liveMessages = response.messages.compactMap { item in
                guard let id = UUID(uuidString: item.id) else { return nil }
                return SpotterPlayWorkoutLiveMessage(id: id, username: item.displayName ?? "Spotter member", message: item.body, createdAt: item.createdAt)
            }
        } catch { /* Reactions are optional; playback must not be interrupted by polling. */ }
    }

    func sendReaction(emoji: String) {
        guard hasOffering, !reactionInFlight else { return }
        reactionInFlight = true
        _Concurrency.Task { @MainActor in
            defer { reactionInFlight = false }
            do {
                let _: SpotterCreatedMessage = try await api.request("v1/spotter/workout/\(activityID)/reactions", method: "POST", body: SpotterSendMessage(body: emoji))
                await refreshReactions()
            } catch { reactionError = error.localizedDescription }
        }
    }

}


// MARK: - Load / Clear

extension SpotterPlayWorkoutSessionManager {

    func loadWorkout(
        _ workout: SpotterPlayWorkout
    ) {

        self.workout =
            workout
    }


    func clearWorkout() {

        self.workout =
            SpotterPlayWorkout(
                id: UUID(),
                name: "",
                description: "",
                exercises: [],
                status: .notStarted,
                startedAt: nil,
                endedAt: nil,
                pausedAt: nil,
                resumedAt: nil,
                pausePeriods: [],
                currentWorkoutExerciseID: nil,
                createdAt: Date(),
                updatedAt: Date()
            )
    }
}


// MARK: - Start SpotterPlayWorkout

extension SpotterPlayWorkoutSessionManager {

    func startWorkout() {

        var updatedWorkout =
            self.workout

        guard updatedWorkout.status ==
                .notStarted
        else {
            return
        }

        let now = Date()

        updatedWorkout.status =
            .active

        updatedWorkout.startedAt =
            updatedWorkout.startedAt ?? now

        updatedWorkout.updatedAt =
            now

        if updatedWorkout
            .currentWorkoutExerciseID == nil {

            updatedWorkout
                .currentWorkoutExerciseID =
                    updatedWorkout
                        .exercises
                        .first?
                        .workoutExerciseId
        }

        let exerciseID =
            updatedWorkout
                .currentWorkoutExerciseID

        self.workout =
            updatedWorkout

        if let exerciseID {

            startExercise(
                id: exerciseID
            )
        }
    }
}


// MARK: - Pause SpotterPlayWorkout

extension SpotterPlayWorkoutSessionManager {

    func pauseWorkout() {

        var updatedWorkout =
            self.workout

        guard updatedWorkout.status ==
                .active
        else {
            return
        }

        let now = Date()

        let exerciseID =
            updatedWorkout
                .currentWorkoutExerciseID

        updatedWorkout.status =
            .paused

        updatedWorkout.pausedAt =
            now

        updatedWorkout.updatedAt =
            now

        updatedWorkout
            .pausePeriods
            .append(
                SpotterPlayWorkoutPausePeriod(
                    startedAt: now
                )
            )

        self.workout =
            updatedWorkout
        
        // MARK: - Voice
            voiceManager.speak(
                "Workout paused."
            )

        if let exerciseID {

            pauseExercise(
                id: exerciseID
            )
        }
    }
}


// MARK: - Resume SpotterPlayWorkout

extension SpotterPlayWorkoutSessionManager {

    func resumeWorkout() {

        var updatedWorkout =
            self.workout

        guard updatedWorkout.status ==
                .paused
        else {
            return
        }

        let now = Date()

        updatedWorkout.status =
            .active

        updatedWorkout.resumedAt =
            now

        updatedWorkout.updatedAt =
            now

        if let index =
                updatedWorkout
                    .pausePeriods
                    .indices
                    .last,
           updatedWorkout
                .pausePeriods[index]
                .endedAt == nil {

            updatedWorkout
                .pausePeriods[index]
                .endedAt =
                    now
        }

        let exerciseID =
            updatedWorkout
                .currentWorkoutExerciseID

        self.workout =
            updatedWorkout
        
        
        // MARK: - Voice

        voiceManager.speak(
            "Workout resumed."
        )

        if let exerciseID {

            resumeExercise(
                id: exerciseID
            )
        }
    }
}


// MARK: - End / Complete SpotterPlayWorkout

extension SpotterPlayWorkoutSessionManager {

    func endWorkout() {

        var updatedWorkout =
            self.workout

        guard updatedWorkout.status !=
                .ended,
              updatedWorkout.status !=
                .completed
        else {
            return
        }

        if let id =
                updatedWorkout
                    .currentWorkoutExerciseID,
           let index =
                exerciseIndex(
                    for: id,
                    in: updatedWorkout
                ),
           updatedWorkout
                .exercises[index]
                .status ==
                .active,
           updatedWorkout
                .exercises[index]
                .tracksSteps {

            savePedometerSegment(
                toExerciseAt: index,
                workout:
                    &updatedWorkout
            )

            pedometer.stopTracking()
        }

        let now = Date()

        updatedWorkout.status =
            .ended

        updatedWorkout.endedAt =
            now

        updatedWorkout.updatedAt =
            now

        self.workout =
        updatedWorkout
        
        // MARK: - Voice
        voiceManager.speak(
               """
               You have completed \(updatedWorkout.name).
               """,
               interruptCurrentSpeech: false
        )
        
    }


    func completeWorkout() {

        var updatedWorkout =
            self.workout

        let now = Date()

        updatedWorkout.status =
            .completed

        updatedWorkout.endedAt =
            now

        updatedWorkout.updatedAt =
            now

        self.workout = updatedWorkout
        
        // MARK: - Voice
        voiceManager.speak(
               """
               You have completed \(updatedWorkout.name).
               """,
               interruptCurrentSpeech: false
        )
        
    }
}


// MARK: - Start Exercise

extension SpotterPlayWorkoutSessionManager {

    func startExercise(
        id: UUID
    ) {

        var updatedWorkout =
            self.workout

        guard let index =
                exerciseIndex(
                    for: id,
                    in: updatedWorkout
                )
        else {
            return
        }

        guard updatedWorkout
            .exercises[index]
            .status ==
                .notStarted
        else {
            return
        }

        let now = Date()

        updatedWorkout
            .exercises[index]
            .status =
                .active

        updatedWorkout
            .exercises[index]
            .startedAt =
                now

        updatedWorkout
            .currentWorkoutExerciseID =
                id

        updatedWorkout.updatedAt =
            now

        self.workout =
            updatedWorkout
        
        
        // MARK: Voice

        let exercise =
            updatedWorkout.exercises[index]

        voiceManager.speak(
            "Starting \(exercise.name). \(exercise.description ?? " ")"
        )

        if updatedWorkout
            .exercises[index]
            .tracksSteps {

            pedometer.startTracking(
                from: now
            )
        }
        
        
        
    }
}


// MARK: - Pause Exercise

extension SpotterPlayWorkoutSessionManager {

    func pauseExercise(
        id: UUID
    ) {

        var updatedWorkout =
            self.workout

        guard let index =
                exerciseIndex(
                    for: id,
                    in: updatedWorkout
                )
        else {
            return
        }

        guard updatedWorkout
            .exercises[index]
            .status ==
                .active
        else {
            return
        }

        let now = Date()

        if updatedWorkout
            .exercises[index]
            .tracksSteps {

            savePedometerSegment(
                toExerciseAt: index,
                workout:
                    &updatedWorkout
            )

            pedometer.stopTracking()
        }

        updatedWorkout
            .exercises[index]
            .status =
                .paused

        updatedWorkout
            .exercises[index]
            .pausedAt =
                now

        updatedWorkout
            .exercises[index]
            .pausePeriods
            .append(
                SpotterPlayWorkoutExercisePausePeriod(
                    startedAt: now
                )
            )

        updatedWorkout.updatedAt =
            now

        self.workout =
            updatedWorkout
        
        // MARK: Voice
        
        let exercise =
        updatedWorkout.exercises[index]
        
        voiceManager.speak(
            "\(exercise.name) paused."
        )
        
    }
}


// MARK: - Resume Exercise

extension SpotterPlayWorkoutSessionManager {

    func resumeExercise(
        id: UUID
    ) {

        var updatedWorkout =
            self.workout

        guard let index =
                exerciseIndex(
                    for: id,
                    in: updatedWorkout
                )
        else {
            return
        }

        guard updatedWorkout
            .exercises[index]
            .status ==
                .paused
        else {
            return
        }

        let now = Date()

        updatedWorkout
            .exercises[index]
            .status =
                .active

        updatedWorkout
            .exercises[index]
            .resumedAt =
                now

        if let pauseIndex =
                updatedWorkout
                    .exercises[index]
                    .pausePeriods
                    .indices
                    .last,
           updatedWorkout
                .exercises[index]
                .pausePeriods[pauseIndex]
                .endedAt == nil {

            updatedWorkout
                .exercises[index]
                .pausePeriods[pauseIndex]
                .endedAt =
                    now
        }

        updatedWorkout
            .currentWorkoutExerciseID =
                id

        updatedWorkout.updatedAt =
            now

        self.workout =
            updatedWorkout
        
        
        // MARK: Voice

        let exercise =
            updatedWorkout.exercises[index]

        voiceManager.speak(
            "Resuming \(exercise.name)."
        )

        if updatedWorkout
            .exercises[index]
            .tracksSteps {

            pedometer.startTracking(
                from: now
            )
        }
    }
}


// MARK: - Complete Exercise

extension SpotterPlayWorkoutSessionManager {

    func completeExercise(
        id: UUID
    ) {

        var updatedWorkout =
            self.workout

        guard let index =
                exerciseIndex(
                    for: id,
                    in: updatedWorkout
                )
        else {
            return
        }

        let now = Date()

        if updatedWorkout
            .exercises[index]
            .tracksSteps,
           updatedWorkout
            .exercises[index]
            .status ==
                .active {

            savePedometerSegment(
                toExerciseAt: index,
                workout:
                    &updatedWorkout
            )

            pedometer.stopTracking()
        }

        updatedWorkout
            .exercises[index]
            .status =
                .completed

        updatedWorkout
            .exercises[index]
            .completedAt =
                now

        updatedWorkout.updatedAt =
            now

        finishWorkoutIfNeeded(
            workout:
                &updatedWorkout,
            at: now
        )

        self.workout =
            updatedWorkout
        
    }
}


// MARK: - Skip Exercise

extension SpotterPlayWorkoutSessionManager {

    func skipExercise(
        id: UUID
    ) {

        var updatedWorkout =
            self.workout

        guard let index =
                exerciseIndex(
                    for: id,
                    in: updatedWorkout
                )
        else {
            return
        }

        let now = Date()

        if updatedWorkout
            .exercises[index]
            .tracksSteps,
           updatedWorkout
            .exercises[index]
            .status ==
                .active {

            savePedometerSegment(
                toExerciseAt: index,
                workout:
                    &updatedWorkout
            )

            pedometer.stopTracking()
        }

        updatedWorkout
            .exercises[index]
            .status =
                .skipped

        updatedWorkout
            .exercises[index]
            .completedAt =
                nil

        updatedWorkout.updatedAt =
            now

        finishWorkoutIfNeeded(
            workout:
                &updatedWorkout,
            at: now
        )

        self.workout =
            updatedWorkout
        
    }
}


// MARK: - Progress

extension SpotterPlayWorkoutSessionManager {

    func workoutProgress() -> Double {

        let workout =
            self.workout

        guard !workout
            .exercises
            .isEmpty
        else {
            return 0
        }

        let finished =
            workout
                .exercises
                .filter {

                    $0.status ==
                        .completed
                    ||
                    $0.status ==
                        .skipped
                }
                .count

        return Double(finished)
            / Double(
                workout.exercises.count
            )
    }
}


// MARK: - Helpers

private extension SpotterPlayWorkoutSessionManager {

    func exerciseIndex(
        for id: UUID,
        in workout: SpotterPlayWorkout
    ) -> Int? {

        workout
            .exercises
            .firstIndex {

                $0.workoutExerciseId ==
                    id
            }
    }


    func finishWorkoutIfNeeded(
        workout: inout SpotterPlayWorkout,
        at date: Date
    ) {

        let allFinished =
            workout
                .exercises
                .allSatisfy {

                    $0.status ==
                        .completed
                    ||
                    $0.status ==
                        .skipped
                }

        guard allFinished else {
            return
        }

        workout.status =
            .completed

        workout.endedAt =
            date

        workout.updatedAt =
            date
        
        // MARK: - Voice
        voiceManager.speak(
               """
               You have completed \(workout.name).
               Preparing the workout summary.
               """,
               interruptCurrentSpeech: false
        )
        
    }


    func savePedometerSegment(
        toExerciseAt index: Int,
        workout: inout SpotterPlayWorkout
    ) {

        guard workout
            .exercises
            .indices
            .contains(index)
        else {
            return
        }

        let snapshot =
            pedometer.snapshot


        // Steps

        workout
            .exercises[index]
            .stepsCompleted +=
                snapshot.steps


        // Distance

        workout
            .exercises[index]
            .pedometerDistanceMeters +=
                snapshot.distanceMeters


        // Floors

        workout
            .exercises[index]
            .floorsAscended +=
                snapshot.floorsAscended

        workout
            .exercises[index]
            .floorsDescended +=
                snapshot.floorsDescended


        // Cadence

        if let cadence =
            snapshot.cadence {

            workout
                .exercises[index]
                .averageCadence =
                    cadence
        }


        // Pace

        if let pace =
            snapshot.pace {

            workout
                .exercises[index]
                .averagePace =
                    pace
        }


        // SpotterPlayWorkout totals

        workout.totalSteps +=
            snapshot.steps

        workout
            .totalPedometerDistanceMeters +=
                snapshot.distanceMeters

        workout
            .totalFloorsAscended +=
                snapshot.floorsAscended

        workout
            .totalFloorsDescended +=
                snapshot.floorsDescended
    }
}

private extension SpotterPlayWorkoutSessionManager {

    func speakWorkoutStarted(
        _ workout: SpotterPlayWorkout
    ) {

        var speech =
            "Starting \(workout.name)."

        let description =
        workout.description?
                .trimmingCharacters(
                    in: .whitespacesAndNewlines
                )

        if ((description?.isEmpty) == nil) {

            speech +=
            " \(description ?? "Enjoy!") "
        }

        voiceManager.speak(
            speech
        )
    }
}

