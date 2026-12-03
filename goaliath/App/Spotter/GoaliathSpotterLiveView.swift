import SwiftUI
import Combine

#if canImport(LiveKit)
import LiveKit

/// LiveKit media adapter ported from the supplied LiveWorkout implementation.
/// No Fifoo socket, activity node, or client-side signing keys are required.
@MainActor
final class GoaliathSpotterLiveKitClient: NSObject, ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var status = "Connecting video…"
    @Published private(set) var remoteTrack: VideoTrack?
    @Published private(set) var videoRevision = 0
    @Published private(set) var cameraOn = false
    @Published private(set) var micOn = false
    @Published private(set) var isTrainer = false
    @Published private(set) var canPublish = false
    private lazy var room = Room(delegate: self)

    func connect(_ credentials: SpotterLiveCredentials) async throws {
        guard let url = URL(string: credentials.serverURL),
              ["wss", "ws"].contains(url.scheme?.lowercased() ?? "") else {
            throw GoaliathAPIError(status: 0, message: "Invalid LiveKit server URL")
        }
        isTrainer = credentials.isTrainer
        canPublish = credentials.canPublish ?? credentials.isTrainer
        status = "Connecting video…"
        try await room.connect(url: url.absoluteString, token: credentials.token)
        connected = true
        status = "LIVE"
        refreshRemoteVideo()
        // Respect privacy: trainer camera and mic remain OFF until explicitly enabled.
    }

    func disconnect() async {
        if canPublish {
            try? await room.localParticipant.setCamera(enabled: false)
            try? await room.localParticipant.setMicrophone(enabled: false)
        }
        await room.disconnect()
        connected = false
        remoteTrack = nil
        videoRevision += 1
        status = "Disconnected"
        micOn = false
        cameraOn = false
    }

    func toggleCamera() async throws {
        guard canPublish, connected else { return }
        let newValue = !cameraOn
        try await room.localParticipant.setCamera(enabled: newValue)
        cameraOn = newValue
    }
    func toggleMic() async throws {
        guard canPublish, connected else { return }
        let newValue = !micOn
        try await room.localParticipant.setMicrophone(enabled: newValue)
        micOn = newValue
    }

    private func refreshRemoteVideo() {
        remoteTrack = room.remoteParticipants.values.lazy.flatMap { $0.videoTracks }
            .compactMap { $0.track as? VideoTrack }.first
        videoRevision += 1
    }
}

extension GoaliathSpotterLiveKitClient: RoomDelegate {
    nonisolated func room(_ room: Room, participant: RemoteParticipant,
                          didSubscribeTrack publication: RemoteTrackPublication) {
        _Concurrency.Task { @MainActor [weak self] in self?.refreshRemoteVideo() }
    }
    nonisolated func room(_ room: Room, participant: RemoteParticipant,
                          didUnsubscribeTrack publication: RemoteTrackPublication) {
        _Concurrency.Task { @MainActor [weak self] in self?.refreshRemoteVideo() }
    }
    nonisolated func room(_ room: Room, didStartReconnectWithMode mode: ReconnectMode) {
        _Concurrency.Task { @MainActor [weak self] in self?.status = "Reconnecting…" }
    }
    nonisolated func room(_ room: Room, didCompleteReconnectWithMode mode: ReconnectMode) {
        _Concurrency.Task { @MainActor [weak self] in
            self?.status = "LIVE"
            self?.refreshRemoteVideo()
        }
    }
    nonisolated func room(_ room: Room, didDisconnectWithError error: LiveKitError?) {
        _Concurrency.Task { @MainActor [weak self] in
            self?.connected = false
            self?.remoteTrack = nil
            self?.status = error == nil ? "Disconnected" : "Video disconnected"
        }
    }
}
#else
// The UI remains buildable without LiveKit but explicitly refuses to play live.
@MainActor
final class GoaliathSpotterLiveKitClient: ObservableObject {
    @Published private(set) var connected = false
    @Published private(set) var status = "LiveKit SDK is not linked"
    @Published private(set) var videoRevision = 0
    @Published private(set) var cameraOn = false
    @Published private(set) var micOn = false
    @Published private(set) var isTrainer = false
    @Published private(set) var canPublish = false
    func connect(_ credentials: SpotterLiveCredentials) async throws {
        throw GoaliathAPIError(status: 503, message: "Add the LiveKit Swift SDK package to the Goaliath target")
    }
    func disconnect() async {}
    func toggleCamera() async throws {}
    func toggleMic() async throws {}
}
#endif

/// LiveKit carries audio/video. REST carries authenticated, persisted class chat.
/// Participants receive read-only video tokens; only the trainer may publish media.
struct GoaliathSpotterLiveView: View {
    let offering: SpotterOffering
    let api: GoaliathAPIClient
    var onConnected: (() async -> Void)? = nil

    @StateObject private var media = GoaliathSpotterLiveKitClient()
    @State private var messages: [SpotterMessage] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var showChat = false
    @State private var problem: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            #if canImport(LiveKit)
            if let track = media.remoteTrack {
                SwiftUIVideoView(track, layoutMode: .fill, renderMode: .auto, isDebugMode: false)
                    .id(media.videoRevision)
                    .ignoresSafeArea()
            }
            #endif
            LinearGradient(colors: [.black.opacity(0.60), .clear, .black.opacity(0.83)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false)
            VStack(spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(offering.title).font(.title3.weight(.bold))
                        Text(offering.trainerName.isEmpty ? "Goaliath trainer" : offering.trainerName)
                            .font(.subheadline)
                        Label(media.status, systemImage: "dot.radiowaves.left.and.right")
                            .font(.caption.weight(.bold)).foregroundStyle(.green)
                    }
                    Spacer()
                }
                Spacer()
                if let problem {
                    Text(problem).font(.caption).padding(12)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 12))
                }
                HStack(spacing: 12) {
                    if !media.connected { Button("Reconnect") { _Concurrency.Task { await connect() } }.buttonStyle(.bordered) }
                    if media.connected, onConnected != nil { Button("Sync attendance") { _Concurrency.Task { await onConnected?() } }.buttonStyle(.bordered) }
                    Button { showChat = true } label: {
                        Label("Class chat", systemImage: "message.fill")
                    }.buttonStyle(.borderedProminent)
                    if media.canPublish {
                        Button {
                            _Concurrency.Task { await controlCamera() }
                        } label: { Label(media.cameraOn ? "Camera off" : "Camera on",
                                         systemImage: media.cameraOn ? "video.slash" : "video") }
                            .buttonStyle(.bordered)
                        Button {
                            _Concurrency.Task { await controlMic() }
                        } label: { Label(media.micOn ? "Mute" : "Unmute",
                                         systemImage: media.micOn ? "mic.slash" : "mic") }
                            .buttonStyle(.bordered)
                    }
                }
                .font(.caption.bold())
                .tint(.white)
            }
            .padding(18)
            .foregroundStyle(.white)
        }
        .task { await connect() }
        .task { await pollMessages() }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { notice in
            guard let domains = notice.userInfo?["domains"] as? Set<String>, domains.contains("spotterChat") else { return }
            _Concurrency.Task { await reloadMessages() }
        }
        .onDisappear { _Concurrency.Task { await media.disconnect() } }
        .sheet(isPresented: $showChat) { chatSheet }
    }

    private var chatSheet: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(messages) { message in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(message.displayName ?? "Member").font(.caption.bold()).foregroundStyle(.secondary)
                                Text(message.body)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(11)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                        }
                    }.padding()
                }
                HStack {
                    TextField("Message the class", text: $draft, axis: .vertical).lineLimit(1...3)
                    Button("Send") { _Concurrency.Task { await sendMessage() } }
                        .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding()
            }
            .navigationTitle("Spotter Chat")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showChat = false } } }
        }
        .presentationDetents([.medium, .large])
    }

    private func connect() async {
        do {
            let credentials: SpotterLiveCredentials = try await api.request(
                "v1/spotter/live/\(offering.id)/token", method: "POST")
            try await media.connect(credentials)
            await onConnected?()
            problem = nil
        } catch { problem = error.localizedDescription }
    }
    private func reloadMessages() async {
        if let result: SpotterMessagesEnvelope = try? await api.request("v1/spotter/live/\(offering.id)/messages"),
           !(_Concurrency.Task<Never, Never>.isCancelled) { messages = result.messages }
    }
    private func pollMessages() async {
        while !_Concurrency.Task<Never, Never>.isCancelled {
            do {
                let result: SpotterMessagesEnvelope = try await api.request(
                    "v1/spotter/live/\(offering.id)/messages")
                messages = result.messages
            } catch { /* Retry on the next foreground poll; keep existing messages. */ }
            try? await _Concurrency.Task.sleep(for: .seconds(5))
        }
    }
    private func sendMessage() async {
        let body = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.count <= 1000 else { return }
        sending = true
        defer { sending = false }
        do {
            let _: SpotterCreatedMessage = try await api.request("v1/spotter/live/\(offering.id)/messages",
                method: "POST", body: SpotterSendMessage(body: body))
            draft = ""
            let result: SpotterMessagesEnvelope = try await api.request("v1/spotter/live/\(offering.id)/messages")
            messages = result.messages
        } catch { problem = error.localizedDescription }
    }
    private func controlCamera() async {
        do { try await media.toggleCamera() } catch { problem = error.localizedDescription }
    }
    private func controlMic() async {
        do { try await media.toggleMic() } catch { problem = error.localizedDescription }
    }
}
