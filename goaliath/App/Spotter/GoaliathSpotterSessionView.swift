import SwiftUI
import AVKit
import Combine

/// Workout execution is authoritative on the server. A catalog booking is optional
/// for an independent workout; partner activities never create online sessions.
struct GoaliathSpotterSessionView: View {
    let activity: GoaliathScheduleActivity
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    @State private var workout: SpotterWorkoutEnvelope?
    @State private var session: SpotterWorkoutSession?
    @State private var booking: SpotterBooking?
    @State private var loading = true
    @State private var processing = false
    @State private var problem: String?
    @State private var revision = 0
    @State private var completed = false
    @State private var ended = false
    @State private var confirmAttendance = false

    var body: some View {
        NavigationStack {
            Group {
                if loading && workout == nil { ProgressView("Preparing Spotter…") }
                else if completed { ContentUnavailableView("Workout completed", systemImage: "checkmark.seal.fill", description: Text("Your Goaliath schedule has been updated.")) }
                else if ended { ContentUnavailableView("Workout ended", systemImage: "xmark.circle") }
                else if let workout {
                    if booking == nil && workout.recommendedOfferingId != nil { recommendation(workout) }
                    else if workout.offering?.kind == .partners { partner(workout) }
                    else if let session, session.status == "active" {
                        if session.kind == .virtualLive, let offering = workout.offering {
                            GoaliathSpotterLiveView(offering: offering, api: live.api, onConnected: { await recordJoin() })
                        } else if !session.exercisePlan.isEmpty {
                            GoaliathSpotterOnDemandView(session: session, busy: processing, onExercise: { index in await recordExercise(index) }, onFinish: { await finish() })
                        } else { independentSession(session) }
                    } else { introduction(workout) }
                } else {
                    VStack(spacing: 18) {
                        ContentUnavailableView("Workout unavailable", systemImage: "figure.run", description: Text(problem ?? "Could not load this workout."))
                        Button("Retry") { revision += 1 }.buttonStyle(.borderedProminent)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Goaliath Spotter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if session?.kind == .virtualLive && session?.status == "active" && !completed && !ended {
                        Button("Finish workout") { _Concurrency.Task { await finish() } }
                            .disabled(processing || session?.firstJoinedAt == nil)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .alert("Spotter", isPresented: Binding(get: { problem != nil && workout != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) { problem = nil }
            } message: { Text(problem ?? "Try again.") }
            .confirmationDialog("Record attendance as completed?", isPresented: $confirmAttendance, titleVisibility: .visible) {
                Button("I completed this workout") { _Concurrency.Task { await finish() } }
                Button("Cancel", role: .cancel) {}
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { notice in
            let domains = notice.userInfo?["domains"] as? Set<String> ?? []
            if !processing && !domains.isDisjoint(with: ["spotter", "app"]) { revision += 1 }
        }
        .task(id: revision) { await reload() }
    }
    private func recommendation(_ w: SpotterWorkoutEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(w.offering?.title ?? activity.title).font(.largeTitle.bold())
            Text("Recommended Spotter workout").font(.headline)
            if let offer = w.offering {
                Text(offer.description)
                Text(offer.priceLabel).font(.headline)
                Text("Reserve this offering to attach it to your existing scheduled activity. No additional activity will be created.").foregroundStyle(.secondary)
                Button("Reserve workout") { _Concurrency.Task { await reserve(offer.id) } }.buttonStyle(.borderedProminent).disabled(processing)
            } else { Text("This recommendation is no longer available.").foregroundStyle(.secondary) }
        }.padding(24)
    }
    private func reserve(_ offeringId: String) async {
        guard !processing else { return }; processing = true
        do {
            let _: SpotterBookResponse = try await live.api.request("v1/spotter/book", method: "POST", body: SpotterReserveRecommendation(offeringId: offeringId, activityId: activity.id), idempotencyKey: "activity-\(activity.id)")
            processing = false
            await reload()
            try? await live.refreshSchedule()
        } catch { processing = false; problem = error.localizedDescription }
    }
    private func introduction(_ w: SpotterWorkoutEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: w.offering?.kind.icon ?? "figure.run").font(.largeTitle).foregroundStyle(.green)
            Text(w.offering?.title ?? activity.title).font(.largeTitle.bold())
            Text(w.offering?.description ?? activity.details).foregroundStyle(.secondary)
            if w.offering?.liveFormat == "one_to_one" { Label("One-to-one training", systemImage: "person.2") }
            Label(activity.startsAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
            Spacer()
            Button { _Concurrency.Task { await start() } } label: {
                Label(w.offering?.kind == .virtualLive ? "Join live workout" : "Start workout", systemImage: "play.fill").frame(maxWidth: .infinity).padding(12)
            }.buttonStyle(.borderedProminent).disabled(processing)
        }.padding(24)
    }
    private func independentSession(_ s: SpotterWorkoutSession) -> some View {
        VStack(spacing: 20) {
            Image(systemName: "figure.run.circle.fill").font(.system(size: 60)).foregroundStyle(.green)
            Text(activity.title).font(.title.bold())
            Text(activity.details).foregroundStyle(.secondary)
            Text("Workout elapsed time").font(.caption)
            Text(s.startedAt, style: .timer).font(.system(size: 44, design: .monospaced)).monospacedDigit()
            Text("Your session is saved. You can leave and return to finish it.").font(.caption).foregroundStyle(.secondary)
            Button("Finish workout") { _Concurrency.Task { await finish() } }.buttonStyle(.borderedProminent).disabled(processing)
        }.padding(24)
    }
    private func partner(_ w: SpotterWorkoutEnvelope) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "building.2.fill").font(.largeTitle).foregroundStyle(.green)
            Text(w.offering?.title ?? activity.title).font(.title.bold())
            Text(w.offering?.partnerName ?? "")
            Label(w.offering?.location ?? "", systemImage: "mappin.circle")
            Text("Registration is handled by the venue. No online workout session is created.").foregroundStyle(.secondary)
            if let raw = w.offering?.bookingURL, let url = URL(string: raw), url.scheme == "https" {
                Link("Register with partner", destination: url).buttonStyle(.bordered)
            }
            Spacer()
            Button("Mark workout completed") { confirmAttendance = true }.buttonStyle(.borderedProminent)
                .disabled(processing || Date() < (w.offering?.startsAt ?? activity.startsAt))
        }.padding(24)
    }
    private func reload() async {
        defer { loading = false }
        guard !live.isPreviewMode else { problem = "Spotter requires a backend session."; return }
        do {
            let result: SpotterWorkoutEnvelope = try await live.api.request("v1/spotter/workout/\(activity.id)")
            guard !_Concurrency.Task<Never, Never>.isCancelled, !processing else { return }
            workout = result; session = result.session; booking = result.booking
            completed = result.activity.status == .completed
            ended = result.activity.status == .cancelled || result.activity.status == .skipped
            problem = nil
        } catch { if !_Concurrency.Task<Never, Never>.isCancelled { problem = error.localizedDescription } }
    }
    private func start() async {
        guard !processing else { return }; processing = true; defer { processing = false }
        do {
            if let o = workout?.offering, o.kind == .virtualLive {
                let _: SpotterLiveCredentials = try await live.api.request("v1/spotter/live/\(o.id)/token", method: "POST")
            }
            let response: SpotterBookingStatusEnvelope = try await live.api.request("v1/spotter/booking/\(activity.id)/start", method: "POST")
            session = response.session; booking = response.booking; problem = nil
            try? await live.refreshSchedule()
        } catch { problem = error.localizedDescription }
    }
    private func recordExercise(_ index: Int) async {
        guard !processing else { return }; processing = true; defer { processing = false }
        do {
            let result: SpotterSessionEnvelope = try await live.api.request("v1/spotter/workout/\(activity.id)/exercises", method: "POST", body: SpotterExerciseResult(index: index))
            session = result.session; problem = nil
        } catch { problem = error.localizedDescription }
    }
    private func recordJoin() async {
        do {
            let result: SpotterSessionEnvelope = try await live.api.request("v1/spotter/workout/\(activity.id)/joined", method: "POST")
            session = result.session; problem = nil
        } catch { problem = error.localizedDescription }
    }
    private func finish() async {
        guard !processing else { return }; processing = true; defer { processing = false }
        do {
            let response: SpotterBookingStatusEnvelope = try await live.api.request("v1/spotter/booking/\(activity.id)/complete", method: "POST")
            booking = response.booking; session = response.session; completed = true; problem = nil
            try? await live.refreshSchedule()
        } catch { problem = error.localizedDescription }
    }
}

/// Index is derived from persisted progress; never advance until the API acknowledges it.
struct GoaliathSpotterOnDemandView: View {
    let session: SpotterWorkoutSession
    let busy: Bool
    let onExercise: (Int) async -> Void
    let onFinish: () async -> Void
    @State private var player: AVPlayer?
    @State private var isPaused = false
    @Environment(\.scenePhase) private var scenePhase
    private var nextIndex: Int? { session.exercisePlan.indices.first { !session.completedIndices.contains($0) } }
    var body: some View {
        VStack(spacing: 16) {
            ProgressView(value: Double(session.completedIndices.count), total: Double(max(1, session.exercisePlan.count))).tint(.green)
            if let index = nextIndex {
                let exercise = session.exercisePlan[index]
                Text("Exercise \(index + 1) of \(session.exercisePlan.count)").font(.caption.bold())
                Text(exercise.name).font(.title2.bold())
                Text("\(exercise.durationSeconds / 60)m \(exercise.durationSeconds % 60)s").foregroundStyle(.secondary)
                if let player { VideoPlayer(player: player).frame(height: 280) }
                else { ContentUnavailableView("Follow exercise instructions", systemImage: "figure.strengthtraining.traditional") }
                Text(exercise.instructions ?? "").frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Button(isPaused ? "Resume" : "Pause") { isPaused.toggle(); if isPaused { player?.pause() } else { player?.play() } }.disabled(player == nil)
                    Button("Repeat") { prepare() }.disabled(player == nil)
                    Spacer()
                    Button("Exercise completed") { _Concurrency.Task { await onExercise(index) } }.buttonStyle(.borderedProminent).disabled(busy)
                }
            } else {
                Label("All exercises completed", systemImage: "checkmark.circle.fill").font(.title2)
                Button("Finish workout") { _Concurrency.Task { await onFinish() } }.buttonStyle(.borderedProminent).disabled(busy)
            }
            Spacer()
        }.padding(20)
        .onAppear { prepare() }
        .onChange(of: nextIndex) { _, _ in prepare() }
        .onDisappear { player?.pause(); player = nil }
        .onChange(of: scenePhase) { _, phase in if phase != .active { player?.pause(); isPaused = true } }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notice in
            guard let index = nextIndex, !busy, let item = notice.object as? AVPlayerItem, item === player?.currentItem else { return }
            _Concurrency.Task { await onExercise(index) }
        }
    }
    private func prepare() {
        player?.pause(); player = nil; isPaused = false
        guard let index = nextIndex, let raw = session.exercisePlan[index].videoURL, let url = URL(string: raw), url.scheme == "https" else { return }
        player = AVPlayer(url: url); player?.play()
    }
}
