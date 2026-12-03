//
//  GoaliathSpotterPlayView.swift
//  Goaliath Spotter On Demand
//
//  Created by Daudi Sagala on 8/10/26.
//


import SwiftUI
import AVKit

// MARK: - Main SpotterPlayWorkout Feed

struct GoaliathSpotterPlayView: View {

    @Environment(SpotterPlayWorkoutSessionManager.self) private var session
    
    private let soundManager = SpotterPlayWorkoutSoundManager.shared

    @Environment(\.scenePhase)
    private var scenePhase

    // MARK: - Paging

    @State private var currentExerciseIndex: Int = 0
    @State private var pageDragOffset: CGFloat = 0
    @State private var isPageTransitioning = false

    // MARK: - Countdown

    @State private var autoPlaySecondsRemaining: Int = 0
    @State private var countdownGeneration: Int = 0

    private let defaultExerciseDuration: TimeInterval = 120

    // MARK: - SpotterPlayWorkout UI

    @State private var showWorkoutStatusOverlay = true
    @State private var showWorkoutCompletionView = false
    @State private var showProgressView = false
    
    @State private var autoplayFinishedExerciseID: UUID?
    @State private var saving = false
    @State private var pendingResult: SpotterPlayExerciseSubmission?
    @State private var pendingReason: ExerciseAdvanceReason = .doneButton
    @State private var saveProblem: String?
    @State private var finishedOnServer = false
    @State private var didInitialize = false

    // MARK: - Body

    var body: some View {

        GeometryReader { geometry in

            ZStack {

                Color.black
                    .ignoresSafeArea()


                // MARK: Exercise Pager

                exercisePager(
                    geometry: geometry
                )
                .zIndex(1)

                // MARK: Exercise Overlay

                if let currentExercise,
                   !showWorkoutCompletionView {

                    GoaliathSpotterPlayOverlay(
                        geometry: geometry,
                        workoutExercise: currentExercise,
                        autoPlaySecondsRemaining:
                            autoPlaySecondsRemaining,

                        onCompleteExercise: {

                            completeButtonTapped(
                                pageHeight:
                                    geometry.size.height
                            )
                        },

                        onPauseExercise: {

                            pauseCurrentExercise()
                        },

                        onResumeExercise: {

                            resumeCurrentExercise()
                        },

                        onExitWorkout: {

                            pauseWorkoutForExit()
                        },
                        
                        liveMessages: session.liveMessages
                        
                    )
                    .zIndex(20)
                }


                // MARK: SpotterPlayWorkout Status

                if showWorkoutStatusOverlay {

                    SpotterPlayWorkoutStatusOverlay(
                        geometry: geometry,
                        showWorkoutStatusOverlay:
                            $showWorkoutStatusOverlay
                    )
                    .zIndex(50)
                }


                // MARK: SpotterPlayWorkout Completed

                if showWorkoutCompletionView {

                    SpotterPlayWorkoutCompletedView(
                        workout: session.workout,

                        onFinished: {

                            showWorkoutCompletionView = false
                            showProgressView = true
                        }
                    )
                    .transition(
                        .scale
                            .combined(with: .opacity)
                    )
                    .zIndex(100)
                }
                if saving {
                    ProgressView("Saving workout…")
                        .padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .zIndex(150)
                }
            } //zs
            .allowsHitTesting(!saving && pendingResult == nil && saveProblem == nil)
            .alert("Workout not saved", isPresented: Binding(get: { saveProblem != nil }, set: { if !$0 { saveProblem = nil } })) {
                Button("Retry") { submitPending(pageHeight: geometry.size.height) }
                Button("Exit and reopen", role: .cancel) { session.exit() }
            } message: { Text(saveProblem ?? "Reconnect to continue.") }
            .alert("Reaction not sent", isPresented: Binding(get: { session.reactionError != nil }, set: { if !$0 { session.reactionError = nil } })) {
                Button("OK", role: .cancel) { session.reactionError = nil }
            } message: { Text(session.reactionError ?? "") }

            // Attaching the gesture to the parent means the
            // vertical swipe can begin almost anywhere on screen,
            // including over the overlay.
            .simultaneousGesture(
                pageDragGesture(
                    pageHeight: geometry.size.height
                )
            )
            .onChange(
                of: autoplayFinishedExerciseID
            ) { _, exerciseID in

                guard let exerciseID else {
                    return
                }

                guard exerciseID ==
                        currentExercise?.workoutExerciseId else {

                    autoplayFinishedExerciseID = nil
                    return
                }

                autoplayFinishedExerciseID = nil

                advanceToNextExercise(
                    reason: .autoplay,
                    pageHeight: geometry.size.height
                )
            }
            
        }
        .ignoresSafeArea()

        // MARK: Progress Report

        .fullScreenCover(
            isPresented: $showProgressView
        ) {

            SpotterPlayWorkoutProgressReportView(
                showProgressView: $showProgressView
            )
        }

        // MARK: Initial Setup

        .onAppear {

            guard !didInitialize else { return }
            didInitialize = true
            initializeWorkout()
            if session.workoutProgress() >= 1 { submitPending(pageHeight: 0) }
        }

        .task {
            guard session.hasOffering else { return }
            while !_Concurrency.Task<Never, Never>.isCancelled && !finishedOnServer {
                await session.refreshReactions()
                do { try await _Concurrency.Task<Never, Never>.sleep(for: .seconds(5)) } catch { return }
            }
        }
        .onChange(of: showProgressView) { _, showing in
            if !showing && finishedOnServer { session.exit() }
        }
        // MARK: SpotterPlayWorkout Started / Resumed / Paused

        .onChange(
            of: session.workout.status
        ) { oldStatus, newStatus in

            handleWorkoutStatusChange(
                from: oldStatus,
                to: newStatus
            )
        }

        // MARK: Status Overlay Closed

        .onChange(
            of: showWorkoutStatusOverlay
        ) { _, isShowing in

            if !isShowing,
               session.workout.status == .active {

                activateCurrentExerciseIfNeeded()
            }
        }

        // MARK: App Lifecycle

        .onChange(
            of: scenePhase
        ) { _, newPhase in

            handleScenePhase(newPhase)
        }

        // MARK: Countdown Task

        .task(
            id: CountdownTaskID(
                exerciseID: currentExercise?.workoutExerciseId,
                workoutStatus: session.workout.status,
                exerciseStatus: currentExercise?.status,
                generation: countdownGeneration
            )
        ) {

            await runExerciseCountdown()
        }
        
        
    }
}


// MARK: - Exercise Pager
private extension GoaliathSpotterPlayView {

    @ViewBuilder
    func exercisePager(
        geometry: GeometryProxy
    ) -> some View {

        ZStack {

            // MARK: Current Page

            if let currentExercise {

                SpotterPlayWorkoutExercisePageView(
                    geometry: geometry,
                    workoutExercise: currentExercise,
                    isWorkoutPaused:
                        session.workout.status != .active || currentExercise.status != .active || saving || showWorkoutStatusOverlay
                )
                // IMPORTANT:
                // Forces SwiftUI to create a completely new
                // page when the exercise changes.
                .id(
                    currentExercise.workoutExerciseId
                )
                .frame(
                    width: geometry.size.width,
                    height: geometry.size.height
                )
                .offset(
                    y: pageDragOffset
                )
                .zIndex(2)
            }


            // MARK: Next Page

            if let nextExercise {

                SpotterPlayWorkoutExercisePageView(
                    geometry: geometry,
                    workoutExercise: nextExercise,
                    isWorkoutPaused: true
                )
                // IMPORTANT:
                // The next exercise also has its own identity.
                .id(
                    nextExercise.workoutExerciseId
                )
                .frame(
                    width: geometry.size.width,
                    height: geometry.size.height
                )
                .offset(
                    y:
                        geometry.size.height
                        + pageDragOffset
                )
                .zIndex(1)
            }
        }
        .frame(
            width: geometry.size.width,
            height: geometry.size.height
        )
        .clipped()
        .background(Color.black)
    }
}


// MARK: - TikTok Style Drag Gesture

private extension GoaliathSpotterPlayView {

    func pageDragGesture(
        pageHeight: CGFloat
    ) -> some Gesture {

        DragGesture(
            minimumDistance: 8,
            coordinateSpace: .local
        )

        .onChanged { value in

            guard canManuallyAdvance else {
                return
            }

            guard !isPageTransitioning else {
                return
            }

            let horizontalMovement =
                abs(value.translation.width)

            let verticalMovement =
                abs(value.translation.height)

            // Ignore horizontal gestures so the exercise
            // details ScrollView still behaves normally.
            guard verticalMovement >
                    horizontalMovement else {
                return
            }

            // IMPORTANT:
            //
            // Only accept upward movement.
            //
            // Positive Y = dragging downward.
            // Negative Y = dragging upward.
            //
            // min(0, ...) prevents the previous exercise
            // from ever appearing.
            pageDragOffset = min(
                0,
                value.translation.height
            )
        }

        .onEnded { value in

            guard !isPageTransitioning else {
                return
            }

            let horizontalMovement =
                abs(value.translation.width)

            let verticalMovement =
                abs(value.translation.height)

            guard verticalMovement >
                    horizontalMovement else {

                snapCurrentPageBack()
                return
            }

            guard canManuallyAdvance else {

                snapCurrentPageBack()
                return
            }

            // Downward swipe:
            // absolutely no backwards navigation.
            guard value.translation.height < 0 else {

                snapCurrentPageBack()
                return
            }

            let distanceThreshold =
                pageHeight * 0.18

            let actualDistance =
                abs(value.translation.height)

            let predictedDistance =
                abs(
                    value.predictedEndTranslation.height
                )

            let shouldAdvance =
                actualDistance >= distanceThreshold
                ||
                predictedDistance >=
                    pageHeight * 0.35

            if shouldAdvance {

                advanceToNextExercise(
                    reason: .manualSwipe,
                    pageHeight: pageHeight
                )

            } else {

                snapCurrentPageBack()
            }
        }
    }


    func snapCurrentPageBack() {

        withAnimation(
            .snappy(
                duration: 0.28,
                extraBounce: 0
            )
        ) {

            pageDragOffset = 0
        }
    }
}


// MARK: - Advance Exercise

private extension GoaliathSpotterPlayView {

    enum ExerciseAdvanceReason {

        case manualSwipe
        case doneButton
        case autoplay
    }


    func advanceToNextExercise(
        reason: ExerciseAdvanceReason,
        pageHeight: CGFloat
    ) {

        guard !isPageTransitioning, !saving, pendingResult == nil,
              let exercise = currentExercise, exercise.status == .active else { return }
        countdownGeneration += 1
        pendingReason = reason
        switch reason {
        case .manualSwipe: updateExerciseStatusForManualSwipe(exercise)
        case .doneButton, .autoplay: session.completeExercise(id: exercise.workoutExerciseId)
        }
        guard let updated = currentExercise else { return }
        pendingResult = SpotterPlayExerciseSubmission(index: currentExerciseIndex, outcome: updated.status == .skipped ? "skipped" : "completed", steps: updated.stepsCompleted, distanceMeters: updated.pedometerDistanceMeters, floorsAscended: updated.floorsAscended, floorsDescended: updated.floorsDescended)
        submitPending(pageHeight: pageHeight)
    }

    func submitPending(pageHeight: CGFloat) {
        guard !saving else { return }
        saving = true
        saveProblem = nil
        _Concurrency.Task { @MainActor in
            do {
                if let pending = pendingResult {
                    let server = try await session.record(pending)
                    // First accepted outcome wins across retries and devices.
                    if let recorded = server.exerciseResults?.first(where: { $0.index == pending.index }) {
                        session.workout.exercises[pending.index].status = recorded.outcome == "skipped" ? .skipped : .completed
                    }
                    pendingResult = nil
                }
                if session.workoutProgress() >= 1 {
                    try await session.finishOnServer()
                    finishedOnServer = true
                }
                saving = false
                continueAfterSave(reason: pendingReason, pageHeight: pageHeight)
            } catch {
                saving = false
                snapCurrentPageBack()
                saveProblem = error.localizedDescription
            }
        }
    }

    func continueAfterSave(reason: ExerciseAdvanceReason, pageHeight: CGFloat) {
        // MARK: SpotterPlayWorkout Completion

        let progress =
            session.workoutProgress()

        if progress >= 1.0 {

            handleWorkoutCompleted()
            return
        }


        guard nextExercise != nil else {

            handleWorkoutCompleted()
            return
        }


        // MARK: Transition

        isPageTransitioning =
            true

        countdownGeneration += 1


        // MARK: Swish Sound

        if (reason == .doneButton) {
            
            soundManager.playLevelUp()
            
        } else if (reason == .autoplay) {
            
            soundManager.playLevelUp()
            
        } else {
            
            soundManager.playSwish()
            
        }


        // MARK: Animate New Exercise

        withAnimation(
            .snappy(
                duration: 0.42,
                extraBounce: 0
            ),
            completionCriteria:
                .logicallyComplete
        ) {

            pageDragOffset =
                -pageHeight

        } completion: {

            finishExercisePageTransition()
        }
    }


    func finishExercisePageTransition() {

        let newIndex =
            currentExerciseIndex + 1

        guard session.workout
            .exercises
            .indices
            .contains(newIndex)
        else {

            pageDragOffset = 0
            isPageTransitioning = false

            return
        }


        // The previous animation is already finished.
        //
        // Now replace the page hierarchy without performing
        // another visual animation.
        var transaction =
            Transaction()

        transaction.animation = nil
        transaction.disablesAnimations = true


        withTransaction(transaction) {

            currentExerciseIndex =
                newIndex

            pageDragOffset = 0
        }


        // Allow SwiftUI to finish replacing A/B with B/C
        // before allowing another transition.
        _Concurrency.Task { @MainActor in

            await _Concurrency.Task<Never, Never>.yield()

            isPageTransitioning = false

            activateCurrentExerciseIfNeeded(
                resetCountdown: true
            )
        }
    }
}


// MARK: - Manual Swipe Status Decision

private extension GoaliathSpotterPlayView {

    func updateExerciseStatusForManualSwipe(
        _ exercise: SpotterPlayWorkoutExercise
    ) {

        guard exercise.status == .active ||
                exercise.status == .paused else {
            return
        }

        let elapsed =
            elapsedTime(
                for: exercise
            )

        let minimumDuration =
            max(
                0,
                exercise.minDuration ?? 0
            )

        print(
            """
            Leaving exercise manually:
            \(exercise.name)
            elapsed: \(elapsed)
            minDuration: \(minimumDuration)
            """
        )

        // Requirement:
        //
        // Once the user has performed the exercise for at
        // least minDuration, count it as completed.
        //
        // Otherwise it is skipped.
        if elapsed >= minimumDuration {

            session.completeExercise(
                id: exercise.workoutExerciseId
            )

        } else {

            session.skipExercise(
                id: exercise.workoutExerciseId
            )
        }
    }


    func elapsedTime(
        for exercise: SpotterPlayWorkoutExercise
    ) -> TimeInterval {

        let total =
            exercise.durationInSeconds
            ?? defaultExerciseDuration

        return max(
            0,
            total -
            Double(autoPlaySecondsRemaining)
        )
    }
}


// MARK: - Done Button

private extension GoaliathSpotterPlayView {

    func completeButtonTapped(
        pageHeight: CGFloat
    ) {

        guard currentExercise?.status ==
                .active else {
            return
        }

        advanceToNextExercise(
            reason: .doneButton,
            pageHeight: pageHeight
        )
    }
}


// MARK: - Pause / Resume

private extension GoaliathSpotterPlayView {

    func pauseCurrentExercise() {

        guard let exercise =
                currentExercise else {
            return
        }

        guard exercise.status ==
                .active else {
            return
        }

        session.pauseExercise(
            id: exercise.workoutExerciseId
        )

        // IMPORTANT:
        //
        // DO NOT RESET
        // autoPlaySecondsRemaining.
        //
        // We simply cancel the running countdown task.
        countdownGeneration += 1
    }


    func resumeCurrentExercise() {

        guard let exercise =
                currentExercise else {
            return
        }

        // MARK: Resume SpotterPlayWorkout First

        // This fixes the previous bug where resumeExercise()
        // could make the exercise active while the workout
        // remained paused.
        //
        // The countdown requires BOTH to be active.
        if session.workout.status == .paused {

            session.resumeWorkout()
        }


        // MARK: Resume Exercise

        if exercise.status == .paused {

            session.resumeExercise(
                id: exercise.workoutExerciseId
            )
        }


        // If the manager's resumeWorkout() already resumes
        // the exercise, this check prevents duplicate work.
        if currentExercise?.status == .paused {

            session.resumeExercise(
                id: exercise.workoutExerciseId
            )
        }


        // IMPORTANT:
        //
        // autoPlaySecondsRemaining is intentionally NOT
        // changed here.
        //
        // 74 seconds before pause -> resumes at 74 seconds.
        countdownGeneration += 1
    }
}


// MARK: - Countdown

private extension GoaliathSpotterPlayView {

    func runExerciseCountdown() async {

        guard let exercise =
                currentExercise else {
            return
        }

        let exerciseID =
            exercise.workoutExerciseId

        // BOTH must be active.
        guard session.workout.status ==
                .active else {
            return
        }

        guard exercise.status ==
                .active else {
            return
        }


        // The countdown value is initialized when an exercise
        // becomes current. We do NOT initialize it here every
        // time the task restarts, because doing so would destroy
        // pause/resume state.
        while autoPlaySecondsRemaining > 0 {

            do {

                try await _Concurrency.Task<Never, Never>.sleep(
                    for: .seconds(1)
                )

            } catch {

                return
            }

            guard !_Concurrency.Task<Never, Never>.isCancelled else {
                return
            }

            guard session.workout.status ==
                    .active else {
                return
            }

            guard
                currentExercise?
                    .workoutExerciseId
                    == exerciseID
            else {
                return
            }

            guard currentExercise?.status ==
                    .active else {
                return
            }

            autoPlaySecondsRemaining -= 1
        }


        // MARK: Countdown Finished

        guard !_Concurrency.Task<Never, Never>.isCancelled else {
            return
        }

        guard session.workout.status ==
                .active else {
            return
        }

        guard
            currentExercise?
                .workoutExerciseId
                == exerciseID
        else {
            return
        }

        guard currentExercise?.status ==
                .active else {
            return
        }

        // Need geometry height to perform page transition.
        //
        // Setting this flag triggers the dedicated autoplay
        // transition through the overlay GeometryReader path.
        autoplayFinishedExerciseID =
            exerciseID
    }
}

// MARK: - Current / Next Exercise

private extension GoaliathSpotterPlayView {

    var currentExercise: SpotterPlayWorkoutExercise? {

        guard session.workout.exercises.indices.contains(
            currentExerciseIndex
        ) else {
            return nil
        }

        return session.workout.exercises[
            currentExerciseIndex
        ]
    }


    var nextExercise: SpotterPlayWorkoutExercise? {

        let index =
            currentExerciseIndex + 1

        guard session.workout.exercises.indices.contains(
            index
        ) else {
            return nil
        }

        return session.workout.exercises[
            index
        ]
    }


    var canManuallyAdvance: Bool {

        guard !showWorkoutCompletionView else {
            return false
        }

        guard !showWorkoutStatusOverlay else {
            return false
        }

        guard !isPageTransitioning else {
            return false
        }

        guard !saving, pendingResult == nil else { return false }

        guard session.workout.status ==
                .active else {
            return false
        }

        guard currentExercise?.status ==
                .active else {
            return false
        }

        return true
    }
}


// MARK: - Initialize SpotterPlayWorkout

private extension GoaliathSpotterPlayView {

    func initializeWorkout() {


        currentExerciseIndex =
            initialExerciseIndex()

        showWorkoutStatusOverlay =
            session.workout.status != .active

        initializeCountdownForCurrentExercise()

        if session.workout.status ==
            .active {

            activateCurrentExerciseIfNeeded()
        }
    }


    func initialExerciseIndex() -> Int {

        guard let currentID =
                session.workout
                    .currentWorkoutExerciseID
        else {
            return 0
        }

        return session.workout.exercises
            .firstIndex {

                $0.workoutExerciseId ==
                    currentID

            } ?? 0
    }
}


// MARK: - Activate Exercise

private extension GoaliathSpotterPlayView {

    func activateCurrentExerciseIfNeeded(
        resetCountdown: Bool = false
    ) {

        guard let exercise =
                currentExercise else {
            return
        }

        session.workout
            .currentWorkoutExerciseID =
                exercise.workoutExerciseId

        if resetCountdown {

            initializeCountdownForCurrentExercise()
        }

        switch exercise.status {

        case .notStarted:

            session.startExercise(
                id: exercise.workoutExerciseId
            )

        case .paused:

            if session.workout.status ==
                .active {

                session.resumeExercise(
                    id: exercise.workoutExerciseId
                )
            }

        case .active:

            break

        case .completed,
             .skipped:

            break
        }

        countdownGeneration += 1
    }


    func initializeCountdownForCurrentExercise() {

        guard let exercise =
                currentExercise else {

            autoPlaySecondsRemaining = 0
            return
        }

        autoPlaySecondsRemaining =
            Int(
                exercise.durationInSeconds
                ?? defaultExerciseDuration
            )
    }
}


// MARK: - SpotterPlayWorkout Status Changes

private extension GoaliathSpotterPlayView {

    func handleWorkoutStatusChange(
        from oldStatus: SpotterPlayWorkoutStatus,
        to newStatus: SpotterPlayWorkoutStatus
    ) {

        switch newStatus {

        case .active:

            activateCurrentExerciseIfNeeded()

            // Restart task using whatever countdown
            // value currently remains.
            countdownGeneration += 1

        case .paused:

            // Stop timer but preserve countdown value.
            countdownGeneration += 1

        case .completed:

            autoPlaySecondsRemaining = 0
            countdownGeneration += 1

        default:

            countdownGeneration += 1
        }
    }
}


// MARK: - App Lifecycle

private extension GoaliathSpotterPlayView {

    func handleScenePhase(
        _ phase: ScenePhase
    ) {

        switch phase {

        case .active:

            break

        case .inactive,
             .background:

            if session.workout.status ==
                .active {

                session.pauseWorkout()
            }

            // Preserve timer value.
            countdownGeneration += 1

        @unknown default:

            break
        }
    }
}


// MARK: - SpotterPlayWorkout Completed

private extension GoaliathSpotterPlayView {

    func handleWorkoutCompleted() {

        countdownGeneration += 1
        autoPlaySecondsRemaining = 0

        if session.workout.status !=
            .completed {

            session.completeWorkout()
        }

        withAnimation(
            .spring(
                response: 0.5,
                dampingFraction: 0.82
            )
        ) {

            showWorkoutCompletionView = true
        }
    }
}


// MARK: - Exit SpotterPlayWorkout

private extension GoaliathSpotterPlayView {

    func pauseWorkoutForExit() {

        if session.workout.status ==
            .active {

            session.pauseWorkout()
        }

        countdownGeneration += 1

        session.exit()
    }
}


// MARK: - Countdown Task Identity

private extension GoaliathSpotterPlayView {

    struct CountdownTaskID: Equatable {

        let exerciseID: UUID?
        let workoutStatus: SpotterPlayWorkoutStatus
        let exerciseStatus:
            SpotterPlayWorkoutExerciseStatus?

        let generation: Int
    }
}


// MARK: - Exercise Page

struct SpotterPlayWorkoutExercisePageView: View {

    var geometry: GeometryProxy
    let workoutExercise: SpotterPlayWorkoutExercise
    var isWorkoutPaused: Bool

    var body: some View {

        ZStack {

            Color.black
                .ignoresSafeArea()

            if let media =
                workoutExercise.media {

                switch media.mediaType {

                case .image:

                    SpotterPlayFullScreenImageView(
                        geometry: geometry,
                        url: media.url
                    )

                case .video:

                    SpotterPlayFullScreenVideoView(
                        url: media.url, isActive: !isWorkoutPaused, cacheKey: workoutExercise.workoutExerciseId
                    )
                }

            } else {

                SpotterPlayNoExerciseMediaView(
                    workoutExercise:
                        workoutExercise
                )
            }
        }
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        )
        .clipped()
    }
}


// MARK: - No Media

struct SpotterPlayNoExerciseMediaView: View {

    let workoutExercise: SpotterPlayWorkoutExercise

    var body: some View {

        ZStack {

            Color.black

            VStack {

                Spacer()

                Image(
                    systemName:
                        "figure.strengthtraining.traditional"
                )
                .font(
                    .system(size: 70)
                )
                .foregroundStyle(
                    .white.opacity(0.7)
                )

                Text(
                    workoutExercise.name
                )
                .font(
                    .title2.bold()
                )
                .foregroundStyle(
                    .white.opacity(0.9)
                )
                .padding(.top)

                Spacer()
            }
        }
    }
}


