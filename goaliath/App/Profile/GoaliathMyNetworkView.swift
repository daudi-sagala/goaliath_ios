import SwiftUI
import Combine

struct GoaliathNetworkMember: Decodable, Identifiable, Equatable {
    let id: String
    let name: String
    let username: String
    let imageURL: String
    let sharedGoals: [String]
    let connectionState: String
    let inNetwork: Bool
    let canRequest: Bool
}
struct GoaliathNetworkPage: Decodable { let members: [GoaliathNetworkMember]; let nextOffset: Int? }
struct GoaliathNetworkMemberEnvelope: Decodable { let member: GoaliathNetworkMember? }
struct GoaliathNetworkMutation: Decodable { let connectionState: String; let blocked: Bool? }
struct GoaliathNetworkSettings: Decodable, Equatable {
    var discoverable: Bool
    var visibility: String
    var acceptsRequests: Bool
    var goalNetworkEnabled: Bool
    let cityKey: String
    let areaKey: String
}
struct GoaliathNetworkPreferences: Encodable { let discoverable: Bool; let visibility: String; let acceptsRequests: Bool; let goalNetworkEnabled: Bool }
enum GoaliathNetworkAction: String, Identifiable {
    case request, accept, decline, cancel, remove, block, unblock
    var id: String { rawValue }
    var title: String {
        switch self {
        case .request: return "Send connection request"
        case .accept: return "Accept connection"
        case .decline: return "Decline request"
        case .cancel: return "Withdraw request"
        case .remove: return "Remove connection"
        case .block: return "Block member"
        case .unblock: return "Unblock member"
        }
    }
    var explanation: String {
        switch self {
        case .request: return "They will receive a request. Direct connections require acceptance."
        case .accept: return "You will become direct connections and can start conversations and send gifts."
        case .remove: return "You may still share a goal network. To stop all network access, use Block."
        case .block: return "This removes your direct connection and prevents shared-goal network access in both directions."
        case .unblock: return "This removes your block; previous friendships are not restored."
        default: return "This does not change shared-goal membership."
        }
    }
}

struct GoaliathMyNetworkView: View {
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var tab = "network"
    @State private var query = ""
    @State private var rows: [GoaliathNetworkMember] = []
    @State private var nextOffset: Int?
    @State private var busy = false
    @State private var error: String?
    @State private var showSettings = false
    @State private var version = UUID()
    private var viewer: String? { live.profile?.userId }
    private var loadKey: String { "\(viewer ?? "")|\(tab)|\(query)|\(version.uuidString)" }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GoaliathMenuPanel {
                    Text("People who share your journey").font(.title2.bold())
                    Text("Your accepted connections and members who share your public goals, when both enable goal networking.")
                        .font(.subheadline).foregroundStyle(GoaliathMenuStyle.muted)
                    Button { showSettings = true } label: { Label("Network privacy & discovery", systemImage: "gearshape") }
                }
                Picker("Network", selection: $tab) {
                    Text("My Network").tag("network")
                    Text("Requests").tag("requests")
                    Text("Find people").tag("search")
                    Text("Blocked").tag("blocked")
                }.pickerStyle(.segmented)
                if tab != "blocked" {
                    TextField(tab == "search" ? "Search by name or username" : "Filter people", text: $query)
                        .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red); Button("Retry") { version = UUID() } }
                if busy && rows.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                if !busy && rows.isEmpty && error == nil {
                    GoaliathMenuPanel {
                        Text(tab == "search" && query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 ? "Enter at least two characters to find people." : tab == "requests" ? "No pending requests." : "No people to show yet.")
                        if tab == "network" { Text("Share an active goal and enable goal networking in privacy settings, or find people and send a connection request.").font(.caption).foregroundStyle(.secondary) }
                    }
                }
                ForEach(rows) { member in
                    GoaliathMenuPanel {
                        HStack(alignment: .top, spacing: 12) {
                            GoaliathMenuAvatar(name: member.name, imageURL: member.imageURL)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(member.name).font(.headline)
                                if !member.username.isEmpty { Text("@\(member.username)").font(.caption).foregroundStyle(.secondary) }
                                if member.connectionState == "accepted" { Label("Direct connection", systemImage: "person.2.fill").font(.caption).foregroundStyle(GoaliathMenuStyle.accent) }
                                ForEach(member.sharedGoals, id: \.self) { goal in Label(goal, systemImage: "target").font(.caption).foregroundStyle(GoaliathMenuStyle.green) }
                            }
                            Spacer(minLength: 0)
                        }
                        GoaliathNetworkMemberActions(member: member) { version = UUID() }
                    }
                }
                if let offset = nextOffset {
                    Button("Load more") { _Concurrency.Task { await load(offset: offset, key: loadKey) } }.disabled(busy)
                }
            }.padding(18).frame(maxWidth: 650).frame(maxWidth: .infinity)
        }
        .background(GoaliathMenuStyle.background.ignoresSafeArea())
        .foregroundStyle(GoaliathMenuStyle.ink).tint(GoaliathMenuStyle.accent)
        .navigationTitle("My Network").navigationBarTitleDisplayMode(.inline)
        .task(id: loadKey) {
            rows = []; nextOffset = nil; busy = true; error = nil
            let key = loadKey
            do { try await _Concurrency.Task.sleep(for: .milliseconds(250)) } catch { return }
            await load(offset: 0, key: key)
        }
        .refreshable { version = UUID() }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { note in
            // Avoid network reads on unrelated realtime updates where possible.
            if let domains = note.userInfo?["domains"] as? Set<String>, domains.contains("app") || domains.contains("discovery") { version = UUID() }
        }
        .sheet(isPresented: $showSettings, onDismiss: { version = UUID() }) { NavigationStack { GoaliathNetworkSettingsView() } }
    }
    @MainActor private func load(offset: Int, key: String) async {
        guard key == loadKey, let viewer else { if key == loadKey { busy = false }; return }
        busy = true
        defer { if key == loadKey { busy = false } }
        do {
            let result = try await live.networkPage(mode: tab, query: query, offset: offset, expectedViewer: viewer)
            guard key == loadKey, !_Concurrency.Task.isCancelled else { return }
            if offset == 0 { rows = result.members } else { let ids = Set(rows.map(\.id)); rows += result.members.filter { !ids.contains($0.id) } }
            nextOffset = result.nextOffset; error = nil
        } catch is CancellationError {} catch { if key == loadKey { self.error = error.localizedDescription } }
    }
}

// Reused on discovery cards and search results; invisible for members who cannot
// be discovered/requested. Account changes cancel in-flight reads and mutations.
struct GoaliathAddToNetworkButton: View {
    let memberID: String
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var member: GoaliathNetworkMember?
    @State private var revision = UUID()
    @State private var error: String?
    private var key: String { "\(live.profile?.userId ?? "")|\(memberID)|\(revision)" }
    var body: some View {
        Group {
            if let member { GoaliathNetworkMemberActions(member: member) { revision = UUID() } }
            else if let error { Button("Retry connection status") { revision = UUID() }.font(.caption).accessibilityHint(error) }
        }
        .task(id: key) {
            member = nil; error = nil
            guard let viewer = live.profile?.userId, viewer != memberID, !live.isPreviewMode else { return }
            let expected = key
            do {
                let result = try await live.networkMember(id: memberID, expectedViewer: viewer)
                guard expected == key, !_Concurrency.Task.isCancelled else { return }
                member = result
            } catch is CancellationError {} catch { if expected == key { self.error = error.localizedDescription } }
        }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { note in
            if let domains = note.userInfo?["domains"] as? Set<String>, domains.contains("app") || domains.contains("discovery") { revision = UUID() }
        }
    }
}

private struct GoaliathNetworkMemberActions: View {
    let member: GoaliathNetworkMember
    let onChange: () -> Void
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var pending: GoaliathNetworkAction?
    @State private var pendingViewer: String?
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if busy { ProgressView() }
            else {
                HStack {
                    switch member.connectionState {
                    case "blocked": Button("Unblock") { choose(.unblock) }.buttonStyle(.bordered)
                    case "accepted": Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green); Button("Remove") { choose(.remove) }.buttonStyle(.bordered)
                    case "incoming": Button("Accept") { choose(.accept) }.buttonStyle(.borderedProminent); Button("Decline") { choose(.decline) }.buttonStyle(.bordered)
                    case "outgoing": Label("Request sent", systemImage: "clock"); Button("Withdraw") { choose(.cancel) }.buttonStyle(.bordered)
                    case "declined": Text("Request declined").foregroundStyle(.secondary)
                    default:
                        if member.canRequest {
                            Button { choose(.request) } label: { Label("Add \(member.name) to my network", systemImage: "person.badge.plus") }.buttonStyle(.borderedProminent)
                        } else if member.inNetwork { Text("Shared-goal network").font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    if member.connectionState != "blocked" {
                        Menu { Button("Block member", role: .destructive) { choose(.block) } } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Member options")
                    }
                }.font(.subheadline)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .confirmationDialog("Network connection", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible, presenting: pending) { action in
            Button(action.title, role: action == .block || action == .remove ? .destructive : nil) {
                let viewer = pendingViewer
                pending = nil; _Concurrency.Task { await perform(action, expectedViewer: viewer) }
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: { action in Text("\(member.name): \(action.explanation)") }
    }
    private func choose(_ action: GoaliathNetworkAction) {
        pendingViewer = live.profile?.userId; pending = action
    }
    @MainActor private func perform(_ action: GoaliathNetworkAction, expectedViewer: String?) async {
        guard !busy, let viewer = expectedViewer, viewer == live.profile?.userId else { return }
        busy = true; error = nil
        defer { busy = false }
        do { _ = try await live.changeNetworkConnection(id: member.id, action: action, expectedViewer: viewer); onChange() }
        catch is CancellationError {} catch { if viewer == live.profile?.userId { self.error = error.localizedDescription } }
    }
}

private struct GoaliathNetworkSettingsView: View {
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    @State private var settings: GoaliathNetworkSettings?
    @State private var original: GoaliathNetworkSettings?
    @State private var error: String?
    @State private var saving = false
    @State private var confirm = false
    var body: some View {
        Form {
            if let current = settings {
                Section("Discoverability") {
                    Toggle("Discoverable by other members", isOn: Binding(get: { settings?.discoverable ?? false }, set: { enabled in
                        settings?.discoverable = enabled
                        if !enabled { settings?.goalNetworkEnabled = false }
                        if enabled && settings?.visibility == "private" { settings?.visibility = "everyone" }
                    }))
                    if current.discoverable {
                        Picker("Who can discover me", selection: Binding(get: { settings?.visibility ?? "everyone" }, set: { settings?.visibility = $0 })) {
                            Text("Everyone").tag("everyone")
                            Text("My Network").tag("myNetwork")
                            Text("City").tag("city").disabled(current.cityKey.isEmpty)
                            Text("Local Area").tag("localArea").disabled(current.cityKey.isEmpty || current.areaKey.isEmpty)
                        }
                    }
                    Toggle("Discover people who share my goals", isOn: Binding(get: { settings?.goalNetworkEnabled ?? false }, set: { enabled in
                        settings?.goalNetworkEnabled = enabled
                        if enabled {
                            settings?.discoverable = true
                            if settings?.visibility == "private" { settings?.visibility = "myNetwork" }
                        }
                    }))
                    Toggle("Accept connection requests", isOn: Binding(get: { settings?.acceptsRequests ?? false }, set: { settings?.acceptsRequests = $0 }))
                }
                Section { Text("Enabling goal networking allows eligible members who also enable it and share an active public goal to join your dynamic network and see My Network content, including existing content. Private goals are never used. Existing accepted connections are not removed when you disable discovery.").font(.footnote) }
                Button("Save preferences") { confirm = true }.disabled(saving || current == original)
            } else if error == nil { ProgressView() }
            if let error { Text(error).foregroundStyle(.red); Button("Retry") { _Concurrency.Task { await load() } } }
        }
        .navigationTitle("Network privacy").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.disabled(saving) } }
        .task(id: live.profile?.userId) { settings = nil; original = nil; await load() }
        .confirmationDialog("Save network privacy preferences?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Confirm and save") { _Concurrency.Task { await save() } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("My Network includes accepted connections and eligible people with shared public goals.") }
    }
    @MainActor private func load() async {
        guard let viewer = live.profile?.userId else { return }
        do { let value = try await live.networkSettings(expectedViewer: viewer); settings = value; original = value; error = nil }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    @MainActor private func save() async {
        guard let viewer = live.profile?.userId, let settings, !saving else { return }
        saving = true; defer { saving = false }
        do { try await live.saveNetworkSettings(settings, expectedViewer: viewer); dismiss() }
        catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
}
