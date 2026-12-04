import Foundation

struct GoaliathReadinessActivity: Decodable, Equatable {
    let kind: String
    let title: String
    let description: String
    let sourceId: String?
    let startsAt: Date
    let endsAt: Date
    let imageUrls: [String]
}
struct GoaliathReadinessCommitment: Decodable, Equatable {
    let id: String
    let title: String
    let startsAt: Date
}
struct GoaliathReadinessPrompt: Decodable, Equatable, Identifiable {
    let id: String
    let key: String
    let mode: String
    let heading: String
    let question: String
    let reason: String
    let parent: GoaliathReadinessCommitment?
    let activity: GoaliathReadinessActivity?
    let actions: [String]
    static let cardType = "activityReadiness"
    static let cardID = "local:activityReadiness"
    var thumbnail: String { activity?.imageUrls.first ?? "" }

}
struct GoaliathReadinessEnvelope: Decodable, Equatable {
    let card: GoaliathReadinessPrompt?
    let confirmedCount: Int
    let nextConfirmed: GoaliathReadinessCommitment?
    let refreshAfterSeconds: Int
    var reason: String? = nil
}
struct GoaliathReadinessAction: Encodable, Equatable {
    let requestId: String
    let promptId: String
    let action: String
    let timeZone: String
    let title: String?
    init(promptId: String, action: String, title: String? = nil) {
        requestId = UUID().uuidString.lowercased()
        self.promptId = promptId; self.action = action; self.title = title
        timeZone = TimeZone.current.identifier
    }
}
struct GoaliathReadinessActionResult: Decodable { let replayed: Bool }

