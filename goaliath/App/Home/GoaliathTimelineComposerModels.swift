import Foundation

struct GoaliathGoalSelection: Encodable {
    let title: String
    let category: UserGoalCategory
    let isPublic: Bool
}
struct GoaliathGoalBatchRequest: Encodable { let goals: [GoaliathGoalSelection] }
struct GoaliathGoalBatchResponse: Decodable { let goals: [UserGoal]; let matchingWarning: String? }

struct GoaliathActivityCatalogItem: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    let description: String
    // Optional so older API deployments remain decodable.
    var imageUrls: [String]? = nil
    var durationMinutes: Int? = nil
    var thumbnailURL: URL? {
        (imageUrls ?? []).compactMap { URL(string: $0) }.first { $0.scheme?.lowercased() == "https" && $0.host != nil && $0.user == nil && $0.password == nil }
    }
}
struct GoaliathActivityCatalogEnvelope: Decodable { let items: [GoaliathActivityCatalogItem] }
struct GoaliathGiftRecipient: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let username: String
}
struct GoaliathGiftRecipientsEnvelope: Decodable { let members: [GoaliathGiftRecipient] }
struct GoaliathComposerSuggestionResult: Decodable { let contentId: String; let kind: String }
struct GoaliathComposerSuggestionInput: Encodable {
    let kind: String
    let title: String
    let description: String
    let durationMinutes: Int
    let steps: [String]
    let scope: String
    let areaName: String?
    let image_urls: [String]
    let video_urls: [String]
    let gif_urls: [String]
}
struct GoaliathComposerPostInput: Encodable {
    let type: String
    let subject: String
    let body: String
    let scope: String
    let areaName: String?
    let expiresAt: Date?
    let goalId: String?
    let image_urls: [String]
    let video_urls: [String]
    let gif_urls: [String]
}
struct GoaliathComposerScheduleInput: Encodable {
    let kind: String
    let sourceId: String?
    let title: String
    let details: String
    let startsAt: Date
    let endsAt: Date?
    let location: String
    let shareConfirmed: Bool
    let scope: String
    let areaName: String?
    let image_urls: [String]
    let video_urls: [String]
    let gif_urls: [String]
}
struct GoaliathComposerGiftInput: Encodable, Equatable {
    let receiverId: String
    let tokenCount: Int
    let message: String
}

struct GoaliathDayContextItem: Decodable, Identifiable {
    let dto: LiveScheduleDTO
    let sourceId: String?
    let managedBooking: Bool
    var id: String { dto.id }
    var activity: GoaliathScheduleActivity { dto.activity }
    private enum CodingKeys: String, CodingKey { case sourceId, managedBooking }
    init(from decoder: Decoder) throws {
        dto = try LiveScheduleDTO(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sourceId = try c.decodeIfPresent(String.self, forKey: .sourceId)
        managedBooking = try c.decodeIfPresent(Bool.self, forKey: .managedBooking) ?? false
    }
}
struct GoaliathDayContextEnvelope: Decodable { let activities: [GoaliathDayContextItem] }
