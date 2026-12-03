import SwiftUI

struct SpotterPlayExerciseSubmission: Encodable {
    let index: Int
    let outcome: String
    let steps: Int
    let distanceMeters: Double
    let floorsAscended: Int
    let floorsDescended: Int
}

enum SpotterPlaySyncError: LocalizedError {
    case sessionChanged
    var errorDescription: String? { "This workout session changed. Exit and reopen Spotter to refresh it." }
}

/// Adapter only: the actual player, paging, overlays and lifecycle come from Fifoo Play.
@MainActor
struct GoaliathSpotterOnDemandView: View {
    @State private var playerSession: SpotterPlayWorkoutSessionManager

    init(session: SpotterWorkoutSession, title: String, details: String, api: GoaliathAPIClient, hasOffering: Bool, onExit: @escaping () -> Void) {
        _playerSession = State(initialValue: SpotterPlayWorkoutSessionManager(
            workout: Self.makeWorkout(session, title: title, details: details),
            api: api, activityID: session.activityId, sessionID: session.id, hasOffering: hasOffering, onExit: onExit
        ))
    }

    var body: some View {
        GoaliathSpotterPlayView()
            .environment(playerSession)
            .preferredColorScheme(.dark)
            .onDisappear {
                // Release resources only when the player itself is removed, not when its report opens.
                if playerSession.workout.status == .active { playerSession.pauseWorkout() }
                SpotterPlayPedometerManager.shared.stopTracking()
                SpotterPlayWorkoutVoiceManager.shared.stop()
                SpotterPlayExerciseVideoCache.shared.removeAll()
            }
    }

    private static func trustedURL(_ raw: String?) -> URL? {
        guard let raw, let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }

    static func makeWorkout(_ session: SpotterWorkoutSession, title: String, details: String) -> SpotterPlayWorkout {
        let skipped = Set(session.skippedIndices ?? [])
        let completed = Set(session.completedIndices)
        let exercises = session.exercisePlan.enumerated().map { index, plan -> SpotterPlayWorkoutExercise in
            let result = session.exerciseResults?.first(where: { $0.index == index })
            let status: SpotterPlayWorkoutExerciseStatus = skipped.contains(index) || result?.outcome == "skipped" ? .skipped : completed.contains(index) ? .completed : .notStarted
            let media: SpotterPlayExerciseMedia? = trustedURL(plan.videoURL).map { .init(mediaType: .video, url: $0) }
                ?? trustedURL(plan.imageURL).map { .init(mediaType: .image, url: $0) }
            let instructions = plan.instructions?.split(whereSeparator: \.isNewline).enumerated().map { offset, step in
                SpotterPlayExerciseInstructionStep(stepNumber: offset + 1, instruction: String(step))
            } ?? []
            let duration = Double(max(1, plan.durationSeconds))
            // Existing catalog does not prescribe a swipe threshold. Use the actual prescribed time,
            // not zero, so an immediate swipe is a skip. Done is explicit completion.
            let minimum = min(duration, max(0, plan.minDuration ?? duration))
            return SpotterPlayWorkoutExercise(
                exerciseId: UUID(uuidString: plan.catalogExerciseId ?? plan.id ?? "") ?? UUID(),
                name: plan.name, media: media,
                exerciseCategory: SpotterPlayExerciseCategory(rawValue: plan.exerciseCategory ?? "") ?? (plan.distanceMeters == nil ? .strength : .cardio),
                equipment: (plan.equipment ?? []).compactMap(SpotterPlayEquipment.init(rawValue:)),
                sets: plan.sets, reps: plan.reps, duration: duration, durationUnit: .seconds,
                minDuration: minimum, distance: plan.distanceMeters, distanceUnit: plan.distanceMeters == nil ? nil : .meters,
                status: status, tracksSteps: plan.tracksSteps ?? (plan.distanceMeters != nil), targetSteps: plan.targetSteps,
                stepsCompleted: result?.steps ?? 0, pedometerDistanceMeters: result?.distanceMeters ?? 0,
                floorsAscended: result?.floorsAscended ?? 0, floorsDescended: result?.floorsDescended ?? 0,
                completedAt: status == .completed ? result?.completedAt : nil,
                instructions: instructions.isEmpty ? nil : .init(steps: instructions), isWorkoutBreak: plan.isWorkoutBreak,
                description: plan.instructions
            )
        }
        let next = exercises.first { $0.status != .completed && $0.status != .skipped }
        let hasProgress = !completed.isEmpty || !skipped.isEmpty
        return SpotterPlayWorkout(id: UUID(uuidString: session.id) ?? UUID(), name: title, description: details,
            exercises: exercises, status: next == nil ? .completed : hasProgress ? .paused : .notStarted,
            startedAt: session.startedAt, endedAt: session.endedAt, currentWorkoutExerciseID: next?.workoutExerciseId,
            totalSteps: exercises.reduce(0) { $0 + $1.stepsCompleted },
            totalPedometerDistanceMeters: exercises.reduce(0) { $0 + $1.pedometerDistanceMeters },
            totalFloorsAscended: exercises.reduce(0) { $0 + $1.floorsAscended },
            totalFloorsDescended: exercises.reduce(0) { $0 + $1.floorsDescended }, createdAt: session.startedAt)
    }
}
