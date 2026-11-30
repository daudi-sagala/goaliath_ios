import SwiftUI

private struct InstantPrompt: Identifiable {
    let title: String
    let icon: String
    let example: String
    let tint: String
    var id: String { title }
    static let all: [Self] = [
        .init(title: "Find a job", icon: "briefcase", example: "I'm looking for a job in ", tint: "DFE8F8"),
        .init(title: "Find food", icon: "fork.knife", example: "I'm looking for a place to eat ", tint: "F8E7D1"),
        .init(title: "Meet people", icon: "person.2", example: "I'd like to meet people who ", tint: "E8E2F6"),
        .init(title: "Work out", icon: "figure.run", example: "I'm looking for a workout partner for ", tint: "DDEFE3"),
        .init(title: "Buy something", icon: "bag", example: "I'm looking to buy ", tint: "F6E1E2"),
        .init(title: "Learn a skill", icon: "graduationcap", example: "I'd like to learn ", tint: "DCECF4"),
        .init(title: "Make plans", icon: "calendar", example: "I'm looking for something to do ", tint: "DFE8F8"),
        .init(title: "Get advice", icon: "lightbulb", example: "I'd like advice about ", tint: "F8E7D1"),
        .init(title: "Find resources", icon: "magnifyingglass", example: "I'm looking for resources to ", tint: "DDEFE3")
    ]
}

struct GoaliathInstantIntentView: View {
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editing: Bool
    @State private var query = ""
    @State private var searchedText = ""
    @State private var activeIntent: GoaliathInstantCreated.Intent?
    @State private var activeText = ""
    @State private var result: GoaliathInstantSearchResult?
    @State private var busy = false
    @State private var requestBusy = false
    @State private var showRequest = false
    @State private var requestTitle = ""
    @State private var error: String?
    @State private var connectionPending: GoaliathInstantMatch?
    @State private var connecting = false
    @State private var requested: Set<String> = []
    @State private var viewer: String?
    private let ink = Color(hex: "263B55")
    private let accent = Color(hex: "526FA5")
    private var clean: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { (3...240).contains(clean.utf16.count) && viewer != nil && viewer == live.profile?.userId && !live.isPreviewMode }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("What are you looking for?").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(ink)
                    Text("Discover people, ideas and resources in your hidden networks. No goal required.").foregroundStyle(.secondary)
                    TextField("Anything you need or want…", text: $query, axis: .vertical)
                        .lineLimit(2...4).focused($editing).padding()
                        .foregroundStyle(ink)
                        .disabled(busy || connecting)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18))
                        .accessibilityLabel("What are you looking for?")
                    HStack {
                        Label("Private search", systemImage: "lock.shield")
                        Spacer()
                        Text("\(clean.utf16.count)/240")
                    }.font(.caption).foregroundStyle(.secondary)
                    Text("Your search is stored for matching, not shared as a post. It stays active for 24 hours.").font(.footnote).foregroundStyle(.secondary)
                    Button { _Concurrency.Task { await search() } } label: {
                        HStack { if busy { ProgressView().tint(.white) } else { Image(systemName: "sparkle.magnifyingglass") }; Text(busy ? "Discovering…" : "Discover my networks") }
                            .font(.headline).frame(maxWidth: .infinity).padding()
                    }.buttonStyle(.borderedProminent).disabled(!valid || busy || connecting)
                    if let error { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red) }
                    if live.isPreviewMode { Text("Sign in to search real networks. Preview data is not searchable.").font(.footnote) }
                    if let result, searchedText == clean {
                        results(result)
                    } else if !busy {
                        Text("Explore an idea").font(.headline).foregroundStyle(ink)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach(InstantPrompt.all) { prompt in
                                Button { query = prompt.example; editing = true } label: {
                                    VStack(spacing: 8) {
                                        Image(systemName: prompt.icon).font(.system(size: 25))
                                        Text(prompt.title).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
                                    }.foregroundStyle(ink).frame(maxWidth: .infinity, minHeight: 86)
                                        .background(Color(hex: prompt.tint), in: RoundedRectangle(cornerRadius: 20))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if valid && !busy && !connecting {
                        Button {
                            requestTitle = clean; showRequest = true; editing = false
                        } label: { Label("Ask my network instead", systemImage: "person.2.badge.plus").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered)
                        Text("A request is separate: you choose its audience before saving or publishing.").font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(20).frame(maxWidth: 650).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(hex: "EDF6F9").ignoresSafeArea())
            .navigationTitle("Discover").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.disabled(busy || connecting || requestBusy) } }
            .navigationDestination(isPresented: $showRequest) {
                GoaliathTimelineDetailsView(option: .request, busy: $requestBusy, onDone: { showRequest = false }, initialTitle: requestTitle)
            }
            .confirmationDialog("Request a connection?", isPresented: Binding(get: { connectionPending != nil }, set: { if !$0 { connectionPending = nil } }), titleVisibility: .visible, presenting: connectionPending) { match in
                Button("Send connection request") { connectionPending = nil; _Concurrency.Task { await connect(match) } }
                Button("Cancel", role: .cancel) { connectionPending = nil }
            } message: { match in Text("Send a connection request to \(match.owner.displayName). This does not send a message or share your search.") }
        }
        .tint(accent)
        .preferredColorScheme(.light)
        .interactiveDismissDisabled(busy || connecting || requestBusy)
        .onAppear { if viewer == nil { viewer = live.profile?.userId } }
        .onChange(of: live.profile?.userId) { _, current in
            if current != viewer { query = ""; searchedText = ""; result = nil; activeIntent = nil; activeText = ""; requested = []; dismiss() }
        }
        .onChange(of: query) { _, _ in error = nil }
    }

    @ViewBuilder private func results(_ result: GoaliathInstantSearchResult) -> some View {
        if result.matches.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("No matching opportunities yet", systemImage: "network").font(.headline)
                Text(result.message ?? "Try a more specific search or ask your network directly.").foregroundStyle(.secondary)
            }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 18))
        } else {
            Text("\(result.matches.count) matching opportunities").font(.headline).foregroundStyle(ink)
            ForEach(result.matches) { match in
                VStack(alignment: .leading, spacing: 9) {
                    Label(match.candidateType == "member" ? "Member" : "Resource", systemImage: match.candidateType == "member" ? "person.crop.circle" : "lightbulb").font(.caption.bold()).foregroundStyle(accent)
                    Text(match.title).font(.title3.bold()).foregroundStyle(ink)
                    Text(match.owner.displayName).font(.subheadline).foregroundStyle(.secondary)
                    if !match.description.isEmpty { Text(match.description).font(.subheadline).foregroundStyle(ink) }
                    ForEach(Array(match.reasons.enumerated()), id: \.offset) { item in
                        Label(item.element, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
                    }
                    Button(requested.contains(match.owner.id) ? "Connection requested" : "Request connection") { connectionPending = match }
                        .buttonStyle(.bordered).disabled(connecting || busy || requested.contains(match.owner.id))
                }.padding().frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        Button("Refresh matches") { _Concurrency.Task { await search() } }.disabled(busy || connecting)
    }

    @MainActor private func search() async {
        guard valid, !busy, !connecting, let viewer else { return }
        let text = clean
        editing = false; busy = true; error = nil
        defer { busy = false }
        do {
            let intent: GoaliathInstantCreated.Intent
            if let activeIntent, activeText == text,
               let expiry = activeIntent.expiresAt, expiry > Date(),
               !(searchedText == text && result?.message != nil) {
                intent = activeIntent
            } else {
                intent = try await live.createInstantIntent(text: text, expectedViewer: viewer)
                guard viewer == live.profile?.userId, clean == text else { return }
                activeIntent = intent; activeText = text
                result = nil
            }
            let response = try await live.instantIntentMatches(id: intent.id, expectedViewer: viewer)
            guard viewer == live.profile?.userId, clean == text else { return }
            result = response; searchedText = text
        } catch is CancellationError { }
        catch { if viewer == live.profile?.userId, clean == text { self.error = error.localizedDescription } }
    }

    @MainActor private func connect(_ match: GoaliathInstantMatch) async {
        guard !connecting, !busy, let viewer, viewer == live.profile?.userId else { return }
        connecting = true; error = nil
        defer { connecting = false }
        do {
            try await live.instantIntentConnect(memberID: match.owner.id, expectedViewer: viewer)
            if viewer == live.profile?.userId { requested.insert(match.owner.id) }
        } catch is CancellationError { }
        catch { if viewer == live.profile?.userId { self.error = error.localizedDescription } }
    }
}
