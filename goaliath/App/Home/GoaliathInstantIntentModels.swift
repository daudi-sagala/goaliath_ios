import Foundation

// Uses existing authenticated matching endpoints; never publishes the search as a post.
struct GoaliathInstantInput: Encodable {
    let text: String
    let sourceType = "search"
    let visibilityScope = "private"
    let expiresAt: Date
}
struct GoaliathInstantCreated: Decodable {
    struct Intent: Decodable { let id: String; let expiresAt: Date? }
    let intent: Intent
}
struct GoaliathInstantSearchResult: Decodable {
    let intentId: String
    let matches: [GoaliathInstantMatch]
    let message: String?
}
struct GoaliathInstantMatch: Decodable, Identifiable {
    struct Owner: Decodable { let id: String; let displayName: String }
    let candidateId: String
    let candidateType: String
    let title: String
    let description: String
    let owner: Owner
    let reasons: [String]
    var id: String { candidateId }
}
struct GoaliathInstantConnectionResponse: Decodable { let requested: Bool }

