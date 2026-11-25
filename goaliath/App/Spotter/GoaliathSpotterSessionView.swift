import SwiftUI
import AVKit
import Combine

/// Entry point for an actual, scheduled workout. A session is never fabricated
/// from a generic workout card: the verified booking is fetched from Goaliath.
struct GoaliathSpotterSessionView: View {
    @State private var realtimeRevision = 0
    let activity: GoaliathScheduleActivity
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss

    @State private var offering: SpotterOffering?
    @State private var booking: SpotterBooking?
    @State private var loading = true
    @State private var processing = false
    @State private var errorMessage: String?
    @State private var sessionStarted = false
    @State private var sessionCompleted = false

    private let green = Color(red: 0.08, green: 0.61, blue: 0.42)

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("Preparing Goaliath Spotter…")
                } else if let offering, let booking {
                    switch offering.kind {
                    case .onDemand:
                        if sessionCompleted {
                            completedView
                        } else if sessionStarted || booking.status == "started" {
                            GoaliathSpotterOnDemandView(offering: offering) {
                                _Concurrency.Task { await markComplete() }
                            }
                        } else {
                            introduction(offering: offering, booking: booking)
                        }
                    case .virtualLive:
                        if sessionCompleted {
                            completedView
                        } else if sessionStarted || booking.status == "started" {
                            GoaliathSpotterLiveView(offering: offering, api: live.api)
                        } else {
                            introduction(offering: offering, booking: booking)
                        }
                    case .partners:
                        partnerView(offering: offering, booking: booking)
                    }
                } else {
                    ContentUnavailableView("Spotter booking not found", systemImage: "figure.strengthtraining.traditional",
                        description: Text(errorMessage ?? "This workout was not booked through Goaliath Spotter. Select a Spotter class when scheduling a new workout."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Goaliath Spotter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if offering?.kind == .virtualLive && sessionStarted && !sessionCompleted {
                        Button("Finish workout") {
                            _Concurrency.Task { await markComplete() }
                        }
                        .disabled(processing)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .alert("Spotter", isPresented: Binding(get: { errorMessage != nil && offering != nil },
                                                    set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "Please try again.") }
        }
         .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { notice in
            let domains = notice.userInfo?["domains"] as? Set<String> ?? []
            if !domains.isDisjoint(with: ["spotter"]) { realtimeRevision &+= 1 }
        }
        .task(id: realtimeRevision) { await loadBooking() }
    }

    private func introduction(offering: SpotterOffering, booking: SpotterBooking) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: offering.kind.icon).font(.system(size: 42)).foregroundStyle(green)
            Text(offering.title).font(.largeTitle.bold())
            Text(offering.description).foregroundStyle(.secondary)
            if let start = offering.startsAt {
                Label(start.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
            } else {
                Label(activity.startsAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
            }
            if !offering.trainerName.isEmpty {
                Label(offering.trainerName, systemImage: "person.crop.circle")
            }
            Spacer()
            Button {
                _Concurrency.Task { await start() }
            } label: {
                HStack {
                    if processing { ProgressView().tint(.white) }
                    Text(offering.kind == .virtualLive ? "Join Live Spotter" : "Start Spotter Workout")
                }
                .font(.headline).frame(maxWidth: .infinity).padding(16)
            }
            .buttonStyle(.borderedProminent).tint(green)
            .disabled(processing || booking.status == "cancelled" || booking.status == "completed")
        }
        .padding(24)
    }

    private var completedView: some View {
        ContentUnavailableView("Spotter workout completed", systemImage: "checkmark.seal.fill",
            description: Text("Your completed workout has been saved to your Goaliath schedule."))
    }

    private func partnerView(offering: SpotterOffering, booking: SpotterBooking) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "building.2.crop.circle.fill").font(.largeTitle).foregroundStyle(green)
            Text(offering.title).font(.title.bold())
            Text(offering.partnerName).font(.headline)
            if !offering.location.isEmpty { Label(offering.location, systemImage: "mappin.circle") }
            if let start = offering.startsAt {
                Label(start.formatted(date: .complete, time: .shortened), systemImage: "calendar")
            }
            Text("Your Goaliath schedule has a pending partner registration. This is not a confirmed gym or studio booking. Complete registration with the partner and follow their instructions.")
                .foregroundStyle(.secondary)
            if let raw = offering.bookingURL, let url = URL(string: raw), url.scheme == "https" {
                Link(destination: url) {
                    Label("Book with \(offering.partnerName.isEmpty ? "partner" : offering.partnerName)", systemImage: "arrow.up.right.square")
                        .font(.headline).frame(maxWidth: .infinity).padding(14)
                }.buttonStyle(.borderedProminent).tint(green)
            } else {
                Text("This partner has not supplied an online registration link. Contact the venue directly.")
                    .foregroundStyle(.orange)
            }
            Spacer()
        }.frame(maxWidth: .infinity, alignment: .leading).padding(22)
    }

    private func loadBooking() async {
        // Do not tear down an active video/workout for a background reconciliation.
        loading = booking == nil
        defer { loading = false }
        guard !live.isPreviewMode else {
            errorMessage = "Spotter requires an authenticated backend session."
            return
        }
        do {
            let result: SpotterBookingEnvelope = try await live.api.request("v1/spotter/booking/by-activity/\(activity.id)")
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            offering = result.offering
            booking = result.booking
            sessionStarted = result.booking.status == "started"
            sessionCompleted = result.booking.status == "completed"
            errorMessage = nil
        } catch { if !_Concurrency.Task<Never, Never>.isCancelled, booking == nil { errorMessage = error.localizedDescription } }
    }

    private func start() async {
        processing = true
        defer { processing = false }
        do {
            guard let offering else { return }
            // For live classes, check video eligibility BEFORE marking the schedule started.
            if offering.kind == .virtualLive {
                let _: SpotterLiveCredentials = try await live.api.request(
                    "v1/spotter/live/\(offering.id)/token", method: "POST")
            }
            let result: SpotterBookingStatusEnvelope = try await live.api.request(
                "v1/spotter/booking/\(activity.id)/start", method: "POST")
            booking = result.booking
            sessionStarted = true
            try? await live.refreshSchedule()
        } catch { errorMessage = error.localizedDescription }
    }

    private func markComplete() async {
        do {
            let result: SpotterBookingStatusEnvelope = try await live.api.request(
                "v1/spotter/booking/\(activity.id)/complete", method: "POST")
            booking = result.booking
            sessionCompleted = true
            try? await live.refreshSchedule()
        } catch { errorMessage = error.localizedDescription }
    }
}

/// exercise-by-exercise recorded media with explicit
/// completion and the ability to pause / repeat
struct GoaliathSpotterOnDemandView: View {
    let offering: SpotterOffering
    let onFinish: () -> Void
    @State private var currentIndex = 0
    @State private var completedIndices: Set<Int> = []
    @State private var player: AVPlayer?
    @State private var isPaused = false
    @Environment(\.scenePhase) private var scenePhase

    private var exercise: SpotterExercise? {
        guard offering.exercises.indices.contains(currentIndex) else { return nil }
        return offering.exercises[currentIndex]
    }

    var body: some View {
        VStack(spacing: 14) {
            if let exercise {
                Text("EXERCISE \(currentIndex + 1) OF \(offering.exercises.count)")
                    .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                ProgressView(value: Double(completedIndices.count), total: Double(max(1, offering.exercises.count)))
                    .tint(.green)
                Text(exercise.name).font(.title2.bold())
                Text("\(exercise.durationSeconds / 60)m \(exercise.durationSeconds % 60)s")
                    .font(.subheadline).foregroundStyle(.secondary)
                Group {
                    if let player {
                        VideoPlayer(player: player)
                    } else {
                        ContentUnavailableView("Recording not available", systemImage: "play.rectangle",
                            description: Text("This exercise has no playable recording. You can follow the instructions below."))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 310)
                .background(.black, in: RoundedRectangle(cornerRadius: 16))
                if let text = exercise.instructions, !text.isEmpty {
                    Text(text).font(.body).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button(isPaused ? "Resume" : "Pause") {
                        isPaused.toggle()
                        if isPaused { player?.pause() } else { player?.play() }
                    }
                    .disabled(player == nil)
                    .buttonStyle(.bordered)
                    Button("Repeat") { preparePlayer() }.buttonStyle(.bordered)
                    Spacer()
                    Button(currentIndex == offering.exercises.count - 1 ? "Finish exercise" : "Next exercise") {
                        advance()
                    }.buttonStyle(.borderedProminent)
                }
                .font(.subheadline)
                Spacer(minLength: 0)
            } else {
                ContentUnavailableView("No exercises", systemImage: "figure.run")
            }
        }
        .padding(20)
        .onAppear { preparePlayer() }
        .onDisappear { player?.pause(); player = nil }
        // Automatically advance when each recording finishes. Exercises with
        // no published video remain manual and do not fake a recording.
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notification in
            guard let finished = notification.object as? AVPlayerItem,
                  let current = player?.currentItem, current === finished else { return }
            advance()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { player?.pause(); isPaused = true }
        }
    }

    private func advance() {
        guard offering.exercises.indices.contains(currentIndex) else { return }
        completedIndices.insert(currentIndex)
        if currentIndex < offering.exercises.count - 1 {
            currentIndex += 1
            preparePlayer()
        } else if completedIndices.count == offering.exercises.count {
            player?.pause()
            onFinish()
        }
    }

    private func preparePlayer() {
        player?.pause()
        guard let raw = exercise?.videoURL, let url = URL(string: raw), url.scheme == "https" else {
            player = nil
            return
        }
        isPaused = false
        player = AVPlayer(url: url)
        player?.play()
    }
}
