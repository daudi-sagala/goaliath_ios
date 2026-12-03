import Foundation

// Goaliath Spotter replaces Fifoo Play (recorded sessions) and LiveWorkout
// (LiveKit sessions). Deliberately separate from Goaliath's existing Workout card.
enum SpotterKind: String, Codable, CaseIterable, Identifiable {
    case onDemand = "on_demand"
    case virtualLive = "virtual_live"
    case partners = "partner"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .onDemand: "On Demand"
        case .virtualLive: "Virtual Live"
        case .partners: "Offline · Partners"
        }
    }
    var icon: String {
        switch self {
        case .onDemand: "play.rectangle.fill"
        case .virtualLive: "video.fill"
        case .partners: "building.2.fill"
        }
    }
    var detail: String {
        switch self {
        case .onDemand: "Follow recorded workouts at your own pace."
        case .virtualLive: "Join live classes or one-to-one training through Goaliath."
        case .partners: "Book in-person classes with gyms and studios."
        }
    }
}

struct SpotterExercise: Codable, Hashable {
    let id: String?
    let name: String
    let durationSeconds: Int
    let videoURL: String?
    let instructions: String?
    let imageURL: String?
    let catalogExerciseId: String?
    let sets: Int?
    let reps: Int?
    let distanceMeters: Double?
    let restSeconds: Int?
    let minDuration: Double?
    let tracksSteps: Bool?
    let targetSteps: Int?
    let exerciseCategory: String?
    let equipment: [String]?
    let isWorkoutBreak: Bool?
}

struct SpotterOffering: Codable, Identifiable, Hashable {
    let id: String
    let kind: SpotterKind
    let liveFormat: String?
    let title: String
    let description: String
    let trainerName: String
    let partnerName: String
    let location: String
    let bookingURL: String?
    let coverURL: String?
    let exercises: [SpotterExercise]
    let startsAt: Date?
    let endsAt: Date?
    let capacity: Int?
    let priceCents: Int
    let currency: String
    let appleProductID: String?

    var priceLabel: String {
        guard priceCents > 0 else { return "Included" }
        return (Double(priceCents) / 100).formatted(.currency(code: currency))
    }
    var isScheduledClass: Bool { kind != .onDemand }
}

struct SpotterBooking: Decodable {
    let id: String
    let offeringId: String
    let activityId: String
    let status: String
    let startedAt: Date?
    let completedAt: Date?
    let completionSource: String?
}

struct SpotterCatalogEnvelope: Decodable { let offerings: [SpotterOffering] }
struct SpotterBookingEnvelope: Decodable {
    let booking: SpotterBooking
    let offering: SpotterOffering
}
struct SpotterBookResponse: Decodable {
    let booking: SpotterBooking
    let offering: SpotterOffering
    let activity: LiveScheduleDTO
    let replayed: Bool
}
struct SpotterBookingStatusEnvelope: Decodable { let booking: SpotterBooking?; let session: SpotterWorkoutSession? }
struct SpotterBookRequest: Encodable {
    let offeringId: String
    let startsAt: Date
    let endsAt: Date?
}
struct SpotterLiveCredentials: Decodable {
    let serverURL: String
    let token: String
    let isTrainer: Bool
    let canPublish: Bool?
    let offeringId: String
}
struct SpotterMessage: Decodable, Identifiable {
    let id: String
    let userId: String
    let displayName: String?
    let body: String
    let createdAt: Date
}
struct SpotterMessagesEnvelope: Decodable { let messages: [SpotterMessage] }
struct SpotterCreatedMessage: Decodable { let message: SpotterMessage }
struct SpotterSendMessage: Encodable { let body: String }

struct SpotterWorkoutSession: Decodable, Identifiable {
    let id: String
    let activityId: String
    let kind: SpotterKind
    let status: String
    let exercisePlan: [SpotterExercise]
    let completedIndices: [Int]
    let skippedIndices: [Int]?
    let exerciseResults: [SpotterRecordedExercise]?
    let startedAt: Date
    let endedAt: Date?
    let firstJoinedAt: Date?
}
struct SpotterWorkoutEnvelope: Decodable {
    let activity: LiveScheduleDTO
    let recommendedOfferingId: String?
    let booking: SpotterBooking?
    let offering: SpotterOffering?
    let session: SpotterWorkoutSession?
}
struct SpotterSessionEnvelope: Decodable { let session: SpotterWorkoutSession }
struct SpotterExerciseResult: Encodable { let index: Int }
struct SpotterAttendance: Decodable, Identifiable {
    let activityId: String
    let memberName: String
    let status: String
    let completionSource: String?
    var id: String { activityId }
}
struct SpotterAttendanceEnvelope: Decodable { let attendance: [SpotterAttendance] }

struct SpotterReserveRecommendation: Encodable { let offeringId: String; let activityId: String }

struct SpotterRecordedExercise: Decodable {
    let index: Int
    let completedAt: Date
    let outcome: String?
    let steps: Int?
    let distanceMeters: Double?
    let floorsAscended: Int?
    let floorsDescended: Int?
}
