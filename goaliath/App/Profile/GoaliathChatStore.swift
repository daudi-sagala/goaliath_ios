import Foundation
import Combine

/// Same type name and public methods as your original ChatStore, but server-backed.
@MainActor
final class GoaliathChatStore: ObservableObject {
    @Published private(set) var conversations: [GoaliathChatConversation] = []
    @Published private(set) var errorMessage: String?
    private(set) var currentUserId: String = ""
    private var api: GoaliathAPIClient?
    private var snapshotGeneration = UUID()
    var isUsingSampleConversations: Bool { api == nil }

    init(currentUserId: String = "", conversations: [GoaliathChatConversation] = []) {
        self.currentUserId = currentUserId
        self.conversations = conversations
    }
    func configure(api: GoaliathAPIClient, currentUserId: String) {
        snapshotGeneration = UUID()
        self.api = api; self.currentUserId = currentUserId
    }
    /// Disable all chat network actions in the explicit sample-data preview.
    func configurePreview() {
        snapshotGeneration = UUID()
        api = nil
        currentUserId = GoaliathMenuDemoData.profile.userId
        conversations = GoaliathMenuDemoData.conversations()
        errorMessage = nil
    }
    func refresh() async {
        guard let api else { return }
        let epoch = snapshotGeneration
        do {
            let result: LiveConversationsEnvelope = try await api.request("v1/conversations")
            guard snapshotGeneration == epoch else { return }
            conversations = result.conversations
            errorMessage = nil
        } catch { if snapshotGeneration == epoch { errorMessage = error.localizedDescription } }
    }
    func applySnapshot(_ items: [GoaliathChatConversation]) {
        guard api != nil else { return }
        snapshotGeneration = UUID()
        conversations = items
    }
    func conversation(_ id: String) -> GoaliathChatConversation? {
        conversations.first(where: { $0.id == id })
    }
    func send(_ body: String, in conversationId: String, media: GoaliathMediaLinks = GoaliathMediaLinks()) {
        _Concurrency.Task { @MainActor in
            do { try await sendConfirmed(body, in: conversationId, media: media, expectedViewer: currentUserId) }
            catch { errorMessage = error.localizedDescription }
        }
    }
    // Pin the token and account across each upload and the eventual message mutation.
    private func privateClient(expectedViewer: String) async throws -> GoaliathAPIClient {
        guard let api, !expectedViewer.isEmpty, currentUserId == expectedViewer,
              let token = try await api.bearerToken(), currentUserId == expectedViewer else { throw CancellationError() }
        return GoaliathAPIClient(baseURL: api.baseURL, bearerToken: { token })
    }
    func uploadAttachment(_ file: URL, expectedViewer: String) async throws -> (url: String, kind: String) {
        let client = try await privateClient(expectedViewer: expectedViewer)
        let uploaded = try await client.uploadMedia(fileURL: file, scope: "private")
        guard currentUserId == expectedViewer else { throw CancellationError() }
        return uploaded
    }
    func sendConfirmed(_ body: String, in conversationId: String, media: GoaliathMediaLinks, expectedViewer: String) async throws {
        let message = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty || media.total > 0 else { return }
        let client = try await privateClient(expectedViewer: expectedViewer)
        let _: LiveCreatedMessage = try await client.request(
            "v1/conversations/\(conversationId)/messages", method: "POST", body: ChatMediaRequest(body: message, image_urls: media.image_urls, video_urls: media.video_urls, gif_urls: media.gif_urls))
        // A refresh failure must not make a committed send appear unsuccessful.
        if currentUserId == expectedViewer { await refresh() }
    }
    func markRead(_ conversationId: String) {
        guard let api else { return }
        _Concurrency.Task { @MainActor in
            do {
                let _: LiveReadResult = try await api.request("v1/conversations/\(conversationId)/read",method:"POST",body: [String:String]())
                await refresh()
            } catch { errorMessage = error.localizedDescription }
        }
    }
    func openSupportConversation() async throws -> String {
        guard let api else { throw GoaliathAPIError(status: 0, message:"Missing API client") }
        let result: LiveConversationCreated = try await api.request("v1/conversations/support",method:"POST",body:[String:String]())
        await refresh()
        return result.conversationId
    }
}
private struct ChatMediaRequest: Encodable { let body: String; let image_urls: [String]; let video_urls: [String]; let gif_urls: [String] }
struct LiveReadResult: Decodable { let markedRead: Bool }
struct LiveConversationCreated: Decodable { let conversationId: String }
