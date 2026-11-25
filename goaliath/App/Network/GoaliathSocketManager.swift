import Foundation
import Combine
import SocketIO

extension Notification.Name {
    static let goaliathRealtimeDidChange = Notification.Name("goaliath.realtime.changed.v1")
}

/// One account-scoped Socket.IO transport. REST remains the authorized data plane.
@MainActor
final class GoaliathSocketManager: ObservableObject {
    enum State: String { case disconnected, connecting, connected, reconnecting }
    @Published private(set) var state: State = .disconnected
    private var manager: SocketIO.SocketManager?
    private var socket: SocketIOClient?
    private var generation = UUID()
    private var heartbeat: _Concurrency.Task<Void, Never>?
    private var onChange: ((Set<String>) -> Void)?
    private var lastReady = false
    static let allDomains: Set<String> = ["app", "chat", "posts", "discovery", "spotter", "spotterChat"]

    func start(url: URL, token: String, onChange: @escaping (Set<String>) -> Void) {
        stop()
        let current = generation
        self.onChange = onChange
        state = .connecting
        let manager = SocketIO.SocketManager(socketURL: url, config: [
            .log(false), .forceWebsockets(true), .reconnects(true),
            .reconnectAttempts(-1), .reconnectWait(2), .reconnectWaitMax(20),
            .handleQueue(DispatchQueue.main)
        ])
        self.manager = manager
        let socket = manager.defaultSocket
        self.socket = socket
        socket.on(clientEvent: .connect) { [weak self] _, _ in
            _Concurrency.Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.state = .connecting
                // Wait for the application-level ready event before declaring live.
            }
        }
        socket.on("goaliath:ready") { [weak self] _, _ in
            _Concurrency.Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.lastReady = true
                self.state = .connected
                self.onChange?(Self.allDomains)
            }
        }
        socket.on("goaliath:changed") { [weak self] data, _ in
            let payload = data.first as? [String: Any]
            let version = payload?["version"] as? Int
            let domains = Set(payload?["domains"] as? [String] ?? [])
            _Concurrency.Task { @MainActor in
                guard let self, self.generation == current, version == 1 else { return }
                let accepted = domains.intersection(Self.allDomains)
                if !accepted.isEmpty { self.onChange?(accepted) }
            }
        }
        socket.on(clientEvent: .disconnect) { [weak self] _, _ in
            _Concurrency.Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.state = .reconnecting; self.lastReady = false
            }
        }
        socket.on(clientEvent: .error) { [weak self] _, _ in
            _Concurrency.Task { @MainActor in
                guard let self, self.generation == current else { return }
                self.state = .reconnecting; self.lastReady = false
            }
        }
        socket.connect(withPayload: ["token": token])
        // Periodic repair also covers old servers, a missed NOTIFY, and time-based expiry.
        heartbeat = _Concurrency.Task { @MainActor [weak self] in
            while !_Concurrency.Task.isCancelled {
                do { try await _Concurrency.Task.sleep(for: .seconds(30)) } catch { return }
                guard let self, self.generation == current else { return }
                self.onChange?(Self.allDomains)
                if self.lastReady, let socket = self.socket {
                    socket.emitWithAck("goaliath:sync:request").timingOut(after: 8) { [weak self] data in
                        let ok = (data.first as? [String: Any])?["ok"] as? Bool == true
                        _Concurrency.Task { @MainActor in
                            guard let self, self.generation == current else { return }
                            if !ok { self.state = .reconnecting; self.lastReady = false }
                        }
                    }
                } else if let socket = self.socket, socket.status == .disconnected {
                    socket.connect(withPayload: ["token": token])
                }
            }
        }
    }

    func stop() {
        generation = UUID(); heartbeat?.cancel(); heartbeat = nil
        socket?.removeAllHandlers(); socket?.disconnect(); manager?.disconnect()
        socket = nil; manager = nil; onChange = nil; lastReady = false; state = .disconnected
    }
}
