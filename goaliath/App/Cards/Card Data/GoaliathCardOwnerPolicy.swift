import Foundation

/// Defense in depth for the Home carousel. The backend remains authoritative
/// about ownership, unread replies, conversation membership and form delivery.
enum GoaliathCardOwnerPolicy {
    static func belongsToViewer(_ card: CardData, userId: String) -> Bool {
        guard !userId.isEmpty else { return false }
        switch card.cardDataTypeId {
        case "post": return card.cardDataType.post?.posterId == userId
        case "activity": return card.ownerId == userId || card.cardDataType.activity?.creatorId == userId
        case "suggestedMeal", "workout", "task": return card.ownerId == userId
        default: return false
        }
    }

    static func shouldShow(_ card: CardData, userId: String) -> Bool {
        // No signed-in user ID means do not try to infer ownership from names.
        guard !userId.isEmpty else { return false }
        switch card.cardDataTypeId {
        case "message":
            // Only a conversation whose *latest* message came from another member.
            return card.cardDataType.message.map { $0.senderId != userId } ?? false
        case "gift":
            // Gifts that the viewer sends belong in the wallet history, not Home.
            return card.cardDataType.gift?.giftReceiver.userId == userId
        case "post":
            guard let post = card.cardDataType.post else { return false }
            if post.posterId == userId && ["request", "requests", "tip", "tips"].contains(post.postType.lowercased()) {
                return post.ownerUpdate == "new_response" || post.ownerUpdate == "expiring"
            }
            return true
        case "formData":
            // Form authorship is not inferred by iOS; only the server may assign forms.
            return card.cardDataType.formData != nil
        default:
            return true
        }
    }
    static func filter(_ cards: [CardData], userId: String) -> [CardData] {
        cards.filter { shouldShow($0, userId: userId) }
    }
}
