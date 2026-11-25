import SwiftUI
import AVKit
import WebKit

// The canonical app.content UUID identifies each suggestion and its replies.
struct GoaliathSuggestionResponse: Decodable, Identifiable {
    let responseId: String
    let contentId: String
    let responderId: String
    let responderName: String
    let responderImageURL: String
    let body: String
    let createdAt: String
    var image_urls: [String] = []
    var video_urls: [String] = []
    var gif_urls: [String] = []
    var id: String { responseId }
}

private struct GoaliathOwnerResponse: Identifiable {
    let id: String
    let name: String
    let authorId: String
    let parentReplyId: String?
    let avatarURL: String
    let body: String
    let date: String
    let media: GoaliathMediaLinks

    init(reply: RequestPostReply) {
        id = reply.replyId
        name = reply.responderName
        authorId = reply.responderId
        parentReplyId = reply.parentReplyId
        avatarURL = reply.responderImageURL
        body = reply.body
        date = reply.createdAt
        media = GoaliathMediaLinks(image_urls: reply.image_urls ?? [],
                                   video_urls: reply.video_urls ?? [],
                                   gif_urls: reply.gif_urls ?? [])
    }
    init(response: GoaliathSuggestionResponse) {
        id = response.responseId
        name = response.responderName
        authorId = response.responderId
        parentReplyId = nil
        avatarURL = response.responderImageURL
        body = response.body
        date = response.createdAt
        media = GoaliathMediaLinks(image_urls: response.image_urls,
                                   video_urls: response.video_urls,
                                   gif_urls: response.gif_urls)
    }
}

/// Owner response history. Owners can answer individual post replies within their thread.
/// Suggestions remain read-only here; counts are not substituted for actual replies.
struct GoaliathOwnerResponsesView: View {
    @State private var realtimeRevision = 0
    let recordId: String
    var reportedCount: Int? = nil
    var initialPostReplies: [RequestPostReply] = []
    var loadPostReplies: ((String) async throws -> [RequestPostReply])? = nil
    var loadSuggestionResponses: ((String) async throws -> [GoaliathSuggestionResponse])? = nil
    var ownerId: String = ""
    /// Only supplied on owned request/tip cards; the authenticated backend verifies ownership and post visibility.
    var onReplyToPost: ((String, String, String) async throws -> Void)? = nil

    @State private var replyingTo: GoaliathOwnerResponse?
    @State private var rows: [GoaliathOwnerResponse] = []
    @State private var loading = false
    @State private var errorText: String?

    private var newestFirst: [GoaliathOwnerResponse] {
        rows.sorted { a, b in
            a.date == b.date ? a.id > b.id : a.date > b.date
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("Replies & responses", systemImage: "bubble.left.and.bubble.right")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(GoaliathCardLook.ink)
                Spacer()
                Text("\(reportedCount ?? rows.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(GoaliathCardLook.muted)
            }
            if loading {
                HStack(spacing: 9) {
                    ProgressView()
                    Text("Loading responses…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if let errorText {
                Text("Couldn't load responses: \(errorText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Retry") { _Concurrency.Task { await load() } }
                    .font(.subheadline.weight(.semibold))
            } else if rows.isEmpty {
                Text("No responses yet")
                    .font(.subheadline)
                    .foregroundStyle(GoaliathCardLook.muted)
            } else {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(newestFirst) { response in
                        HStack(alignment: .top, spacing: 10) {
                            GoaliathCardAvatarView(imageURL: response.avatarURL,
                                                   name: response.name.isEmpty ? "Member" : response.name,
                                                   size: 34)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(response.name.isEmpty ? "Goaliath member" : response.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(GoaliathCardLook.ink)
                                if !response.body.isEmpty {
                                    Text(response.body)
                                        .font(.subheadline)
                                        .foregroundStyle(GoaliathCardLook.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let parent = response.parentReplyId,
                                   let parentAuthor = rows.first(where: { $0.id == parent }) {
                                    Text("In reply to \(parentAuthor.name.isEmpty ? "a member" : parentAuthor.name)")
                                        .font(.caption)
                                        .foregroundStyle(GoaliathCardLook.muted)
                                }
                                GoaliathOwnerMediaGallery(media: response.media, compact: true)
                                HStack {
                                    Text(GoaliathHumanDate.display(response.date))
                                        .font(.caption2)
                                        .foregroundStyle(GoaliathCardLook.muted)
                                    Spacer()
                                    if !ownerId.isEmpty, response.authorId != ownerId,
                                       loadPostReplies != nil, onReplyToPost != nil {
                                        Button {
                                            replyingTo = response
                                        } label: {
                                            Label("Reply", systemImage: "arrowshape.turn.up.left")
                                                .font(.caption.weight(.semibold))
                                        }
                                        .buttonStyle(.borderless)
                                        .accessibilityLabel("Reply to \(response.name.isEmpty ? "member" : response.name)")
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(GoaliathCardLook.canvas, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                if let reportedCount, reportedCount > rows.count {
                    Text("Showing \(rows.count) of \(reportedCount) responses")
                        .font(.caption)
                        .foregroundStyle(GoaliathCardLook.muted)
                }
            }
        }
         .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { notice in
            let domains = notice.userInfo?["domains"] as? Set<String> ?? []
            if !domains.isDisjoint(with: ["posts", "app", "discovery"]) { realtimeRevision &+= 1 }
        }
        .task(id: "\(recordId):\(realtimeRevision)") { await load() }
        .sheet(item: $replyingTo) { target in
            GoaliathOwnerReplyComposer(memberName: target.name) { text in
                guard let onReplyToPost else { return }
                try await onReplyToPost(recordId, target.id, text)
                await load() // Show the saved threaded reply without leaving the owner card.
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @MainActor
    private func load() async {
        guard !recordId.isEmpty else { return }
        loading = true
        errorText = nil
        defer { loading = false }
        do {
            if let loadPostReplies {
                let result = try await loadPostReplies(recordId)
                guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
                rows = result.map { GoaliathOwnerResponse(reply: $0) }
            } else if let loadSuggestionResponses {
                let result = try await loadSuggestionResponses(recordId)
                guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
                rows = result.map { GoaliathOwnerResponse(response: $0) }
            } else {
                rows = initialPostReplies.filter { $0.postId == recordId }
                    .map { GoaliathOwnerResponse(reply: $0) }
            }
        } catch {
            if !_Concurrency.Task<Never, Never>.isCancelled { errorText = error.localizedDescription }
        }
    }
}

/// Posts-only owner reply composer; waits for the API success before dismissing.
private struct GoaliathOwnerReplyComposer: View {
    let memberName: String
    let onSend: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isSending = false
    @State private var errorText: String?

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Replying to \(memberName.isEmpty ? "a member" : memberName)") {
                    TextEditor(text: $text)
                        .frame(minHeight: 130)
                        .accessibilityLabel("Your reply")
                    HStack {
                        Spacer()
                        Text("\(text.count) / 4000")
                            .font(.caption)
                            .foregroundStyle(text.count > 4000 ? .red : .secondary)
                    }
                }
                if let errorText {
                    Text(errorText).font(.caption).foregroundStyle(.red)
                }
            }
            .navigationTitle("Reply to response")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isSending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { _Concurrency.Task { await submit() } }
                        .fontWeight(.semibold)
                        .disabled(isSending || trimmed.isEmpty || trimmed.count > 4000)
                }
            }
        }
    }

    @MainActor
    private func submit() async {
        guard !isSending, !trimmed.isEmpty, trimmed.count <= 4000 else { return }
        isSending = true
        errorText = nil
        defer { isSending = false }
        do {
            try await onSend(trimmed)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct GoaliathOwnerMediaGallery: View {
    let media: GoaliathMediaLinks
    var compact = false

    // Empty canonical arrays occur on older records; retain their legacy media.
    static func urls(_ canonical: [String]?, fallback: [String]) -> [String] {
        guard let canonical, !canonical.isEmpty else { return fallback }
        return canonical
    }

    private var mediaWidth: CGFloat { compact ? 110 : 216 }
    private var mediaHeight: CGFloat { compact ? 92 : 164 }

    var body: some View {
        if media.total > 0 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(media.image_urls, id: \.self) { item in
                        if let url = URL(string: item), url.scheme == "https" {
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFill()
                                } else {
                                    Image(systemName: "photo")
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .foregroundStyle(GoaliathCardLook.muted)
                                }
                            }
                            .frame(width: mediaWidth, height: mediaHeight)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    ForEach(media.video_urls, id: \.self) { item in
                        if let url = URL(string: item), url.scheme == "https" {
                            VideoPlayer(player: AVPlayer(url: url))
                                .frame(width: mediaWidth, height: mediaHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    ForEach(media.gif_urls, id: \.self) { item in
                        if let url = URL(string: item), url.scheme == "https" {
                            GoaliathOwnerGIF(url: url)
                                .frame(width: mediaWidth, height: mediaHeight)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                }
            }
            .accessibilityLabel("Media attachments")
        }
    }
}

private struct GoaliathOwnerGIF: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.load(URLRequest(url: url))
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) { }
}
