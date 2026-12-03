import SwiftUI

import PhotosUI

import CoreTransferable

import UniformTypeIdentifiers

// MARK: - Models (kept separate from existing CardData / Activity / Task types)

enum TimelineCreationKind: String, CaseIterable, Codable, Sendable, Identifiable {

    case request, goal, meal, place, shopping, connection, learning

    case gift, workout, task, activity, tip

    var id: String { rawValue }

    var title: String {

        switch self {

        case .request: return "Request"

        case .goal: return "Goal"

        case .meal: return "Meal"

        case .place: return "Place to visit"

        case .shopping: return "Shopping"

        case .connection: return "Meet people"

        case .learning: return "Learning"

        case .gift: return "Gift"

        case .workout: return "Workout"

        case .task: return "Task"

        case .activity: return "Activity"

        case .tip: return "Tip"

        }

    }

    var usesExpiration: Bool { self == .request || self == .goal }

    var dateTitle: String {

        switch self {

        case .gift: return "When to send"

        case .request, .goal: return "Start looking"

        default: return "Scheduled For"

        }

    }

}

// Public sharing/audience choice, independent of the timeline item kind.
// No geolocation permission is requested. City/area names are entered manually.
enum TimelineVisibilityScope: String, CaseIterable, Codable, Sendable, Identifiable {
    case privateOnly = "private"
    case connections = "connections"
    case localArea = "local_area"
    case city = "city"
    case everyone = "everyone"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .privateOnly: return "Private"
        case .connections: return "My Network"
        case .localArea: return "Local Area"
        case .city: return "City"
        case .everyone: return "Everyone"
        }
    }

    var subtitle: String {
        switch self {
        case .privateOnly: return "Only you"
        case .connections: return "Accepted connections and eligible members sharing public goals"
        case .localArea: return "Members in your profile neighborhood or area"
        case .city: return "Members in your profile city"
        case .everyone: return "All Goaliath members"
        }
    }

    var icon: String {
        switch self {
        case .privateOnly: return "lock.shield.fill"
        case .connections: return "person.2.fill"
        case .localArea: return "mappin.circle.fill"
        case .city: return "building.2.fill"
        case .everyone: return "globe.americas.fill"
        }
    }

    var requiresArea: Bool { self == .localArea || self == .city }

    static func creationOptions(allowsPrivate: Bool) -> [Self] {
        [.everyone, .city, .localArea, .connections] + (allowsPrivate ? [.privateOnly] : [])
    }

    static func fromAPI(_ value: String) -> Self? {
        switch value {
        case "myNetwork": return .connections
        case "localArea": return .localArea
        default: return Self(rawValue: value)
        }
    }

    func audienceDescription(area: String?) -> String {
        let trimmed = area?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        switch self {
        case .privateOnly: return "Only you can see this entry."
        case .connections: return "Visible to accepted connections and eligible members who share active public goals. Your audience can change as your goals and network change."
        case .localArea:
            return trimmed.isEmpty
                ? "Visible to members in your profile city and local area."
                : "Visible to members in your profile city and local area (\(trimmed))."
        case .city:
            return trimmed.isEmpty
                ? "Visible to members in your profile city."
                : "Visible to members in your profile city if it matches \(trimmed)."
        case .everyone: return "Visible to all Goaliath members once published."
        }
    }

    func compactLabel(area: String?) -> String {
        let trimmed = area?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if requiresArea && !trimmed.isEmpty { return "\(title) · \(trimmed)" }
        return title
    }
}

/// Schedule lifecycle. Only the first three states appear in the daily schedule.
/// Skipped/cancelled entries are kept in storage but hidden from this screen.
enum TimelineScheduleStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case scheduled, confirmed, inProgress, completed, skipped, cancelled

    var id: String { rawValue }

    var title: String { self == .inProgress ? "In progress" : rawValue.capitalized }

    var isShownOnDailySchedule: Bool {
        self == .scheduled || self == .confirmed || self == .inProgress || self == .completed
    }
}

enum TimelineAttachmentKind: String, Codable, Sendable { case image, video }

struct TimelineDraftAttachment: Identifiable, Codable, Sendable {

    let id: UUID

    let kind: TimelineAttachmentKind

    /// File name relative to Application Support/GoaliathTimeline/Media/<draft-id>/.

    let fileName: String

}

struct TimelineCreationDraft: Codable, Identifiable, Sendable {

    let id: UUID

    var kind: TimelineCreationKind

    var title: String

    var description: String

    var startsAt: Date

    var expiresAt: Date?

    var createdAt: Date

    var attachments: [TimelineDraftAttachment]
    var image_urls: [String] = []
    var video_urls: [String] = []
    var gif_urls: [String] = []
    var location: String? = nil

    // Defaults preserve existing call sites that construct a draft without a scope.
    var visibilityScope: TimelineVisibilityScope = .privateOnly
    var visibilityArea: String? = nil

    /// Explicit lifecycle set by scheduling, confirmation or completion actions.
    /// Nil means this entry is not currently marked as scheduled.
    var scheduleStatus: TimelineScheduleStatus? = nil

    /// Recorded when Begin is tapped; needed for activities without a defined end.
    var actualStartedAt: Date? = nil

    /// Published Spotter offering selected for this scheduled workout.
    var spotterOfferingId: String? = nil

    /// Legacy locally saved activity/meal/workout/task entries had no status.
    /// Treat them as planned; other kinds remain off the daily schedule unless
    /// an explicit scheduleStatus is assigned by the owning feature.
    var effectiveScheduleStatus: TimelineScheduleStatus? {
        if let scheduleStatus { return scheduleStatus }
        switch kind {
        case .activity, .meal, .workout, .task:
            return .scheduled
        default:
            return nil
        }
    }

}

// Older entries.json files have no visibility fields. Decoding them defaults to
// Private, instead of failing or silently making historical entries public.
extension TimelineCreationDraft {
    private enum CodingKeys: String, CodingKey {
        case id, kind, title, description, startsAt, expiresAt, createdAt
        case attachments, image_urls, video_urls, gif_urls, location, visibilityScope, visibilityArea, scheduleStatus, actualStartedAt, spotterOfferingId
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        kind = try values.decode(TimelineCreationKind.self, forKey: .kind)
        title = try values.decode(String.self, forKey: .title)
        description = try values.decode(String.self, forKey: .description)
        startsAt = try values.decode(Date.self, forKey: .startsAt)
        expiresAt = try values.decodeIfPresent(Date.self, forKey: .expiresAt)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        attachments = try values.decode([TimelineDraftAttachment].self, forKey: .attachments)
        image_urls = try values.decodeIfPresent([String].self, forKey: .image_urls) ?? []
        video_urls = try values.decodeIfPresent([String].self, forKey: .video_urls) ?? []
        gif_urls = try values.decodeIfPresent([String].self, forKey: .gif_urls) ?? []
        location = try values.decodeIfPresent(String.self, forKey: .location)
        visibilityScope = try values.decodeIfPresent(TimelineVisibilityScope.self, forKey: .visibilityScope) ?? .privateOnly
        visibilityArea = try values.decodeIfPresent(String.self, forKey: .visibilityArea)
        scheduleStatus = try values.decodeIfPresent(TimelineScheduleStatus.self, forKey: .scheduleStatus)
        actualStartedAt = try values.decodeIfPresent(Date.self, forKey: .actualStartedAt)
        spotterOfferingId = try values.decodeIfPresent(String.self, forKey: .spotterOfferingId)
    }
}

/// Optional callback for the backend: the local draft is saved first, then this is invoked.

/// Keeping the local copy means a transient backend error never discards the user's work.

typealias TimelineDraftPublisher = (TimelineCreationDraft) async throws -> Void

// MARK: - Local file-backed store

enum GoaliathTimelineStore {

    private static func folder() throws -> URL {

        let manager = FileManager.default

        let folder = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]

            .appendingPathComponent("GoaliathTimeline", isDirectory: true)

        try manager.createDirectory(at: folder, withIntermediateDirectories: true)

        return folder

    }

    static func loadDrafts() throws -> [TimelineCreationDraft] {

        let location = try folder().appendingPathComponent("entries.json")

        guard FileManager.default.fileExists(atPath: location.path) else { return [] }

        return try JSONDecoder().decode([TimelineCreationDraft].self, from: Data(contentsOf: location))

    }

    static func save(

        _ draft: TimelineCreationDraft,

        stagedMedia: [TimelineStagedMedia]

    ) throws -> TimelineCreationDraft {

        let root = try folder()

        let assetFolder = root.appendingPathComponent("Media", isDirectory: true)

            .appendingPathComponent(draft.id.uuidString, isDirectory: true)

        try FileManager.default.createDirectory(at: assetFolder, withIntermediateDirectories: true)

        var stored = draft

        stored.attachments = []

        for item in stagedMedia {

            let fileExt = item.url.pathExtension.isEmpty

                ? (item.kind == .image ? "jpg" : "mov") : item.url.pathExtension

            let name = "\(item.id.uuidString).\(fileExt)"

            let destination = assetFolder.appendingPathComponent(name)

            if FileManager.default.fileExists(atPath: destination.path) {

                try FileManager.default.removeItem(at: destination)

            }

            try FileManager.default.copyItem(at: item.url, to: destination)

            stored.attachments.append(

                TimelineDraftAttachment(id: item.id, kind: item.kind, fileName: name)

            )

        }

        var all = try loadDrafts()

        all.removeAll { $0.id == stored.id }

        all.insert(stored, at: 0)

        let encoded = try JSONEncoder().encode(all)

        try encoded.write(to: root.appendingPathComponent("entries.json"), options: .atomic)
        NotificationCenter.default.post(name: .goaliathTimelineDidChange, object: nil)

        return stored

    }

    /// Update status for an existing device-saved schedule entry. Does not
    /// claim to update a remote authoritative schedule.
    static func updateScheduleStatus(id: UUID, to status: TimelineScheduleStatus) throws {
        var drafts = try loadDrafts()
        guard let index = drafts.firstIndex(where: { $0.id == id }) else {
            throw CocoaError(.fileNoSuchFile)
        }
        drafts[index].scheduleStatus = status
        if status == .inProgress && drafts[index].actualStartedAt == nil {
            drafts[index].actualStartedAt = Date()
        }
        let encoded = try JSONEncoder().encode(drafts)
        try encoded.write(to: try folder().appendingPathComponent("entries.json"), options: .atomic)
        NotificationCenter.default.post(name: .goaliathTimelineDidChange, object: nil)
    }

    static func updateScheduleDetails(id: UUID, title: String, details: String,
                                     startsAt: Date, endsAt: Date?, location: String) throws {
        var drafts = try loadDrafts()
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        guard ![TimelineScheduleStatus.completed, .skipped, .cancelled].contains(drafts[index].effectiveScheduleStatus ?? .scheduled) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        drafts[index].title=title
        drafts[index].description=details
        drafts[index].startsAt=startsAt
        drafts[index].expiresAt=endsAt
        drafts[index].location=location.trimmingCharacters(in: .whitespacesAndNewlines)
        let encoded=try JSONEncoder().encode(drafts)
        try encoded.write(to: try folder().appendingPathComponent("entries.json"), options:.atomic)
        NotificationCenter.default.post(name: .goaliathTimelineDidChange, object:nil)
    }

    static func attachmentURL(_ item: TimelineDraftAttachment, draftID: UUID) throws -> URL {
        try folder().appendingPathComponent("Media", isDirectory: true)

            .appendingPathComponent(draftID.uuidString, isDirectory: true)

            .appendingPathComponent(item.fileName)

    }

}

struct TimelineStagedMedia: Identifiable, Sendable {

    let id: UUID

    let kind: TimelineAttachmentKind

    let url: URL

}

/// PhotosPicker uses FileRepresentation for large movies, avoiding loading video files into RAM.

private struct TimelineImportedMovie: Transferable {

    let fileURL: URL

    static var transferRepresentation: some TransferRepresentation {

        FileRepresentation(contentType: .movie) { movie in

            SentTransferredFile(movie.fileURL)

        } importing: { received in

            let source = received.file

            let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension

            let destination = FileManager.default.temporaryDirectory

                .appendingPathComponent(UUID().uuidString)

                .appendingPathExtension(ext)

            try FileManager.default.copyItem(at: source, to: destination)

            return TimelineImportedMovie(fileURL: destination)

        }

    }

}

// MARK: - Two-screen creation flow

struct AddToTimelineSheet: View {
    var firstName: String? = nil
    var promptUsageCounts: [String: Int] = [:]
    // Source compatibility for existing callers. Creation is now server-authoritative
    // through GoaliathLiveStore, not local-draft persistence or legacy callbacks.
    var onSaved: ((TimelineCreationDraft) -> Void)? = nil
    var onPublish: TimelineDraftPublisher? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var path: [GoaliathTimelineOption] = []
    @State private var showInstantIntent = false
    @State private var busy = false
    private let ink = Color(hex: "263B55")
    private let muted = Color(hex: "637D91")
    private let accent = Color(hex: "526FA5")

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(firstName.flatMap { $0.isEmpty ? nil : $0 }.map { "What would you like to add, \($0)?" } ?? "What would you like to add?")
                            .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(ink)
                        Text("Ask your network, share something useful, or plan your next step.")
                            .font(.subheadline).foregroundStyle(muted)
                    }
                    Button { showInstantIntent = true } label: {
                        Label("I'm looking for…", systemImage: "magnifyingglass")
                            .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                            .padding().foregroundStyle(ink)
                            .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    }.buttonStyle(.plain)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 12) {
                        ForEach(GoaliathTimelineOption.allCases) { option in
                            NavigationLink(value: option) { optionTile(option) }.buttonStyle(.plain)
                        }
                    }
                    Text("Choose an option to fill in the details. Nothing is shared until you confirm.")
                        .font(.footnote).foregroundStyle(muted)
                }
                .padding(20).frame(maxWidth: 700).frame(maxWidth: .infinity)
            }
            .background(Color(hex: "EDF6F9").ignoresSafeArea())
            .navigationTitle("Add to Timeline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cancel") { dismiss() } } }
            .navigationDestination(for: GoaliathTimelineOption.self) { option in
                if option == .goal {
                    ScrollView {
                        GoaliathGoalPickerContent(onSavingChanged: { busy = $0 })
                            .padding(20).frame(maxWidth: 650).frame(maxWidth: .infinity)
                    }
                    .background(Color(hex: "EDF6F9").ignoresSafeArea())
                    .navigationTitle("Add Goals").navigationBarTitleDisplayMode(.inline)
                    .navigationBarBackButtonHidden(busy)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() }.disabled(busy) } }
                } else {
                    GoaliathTimelineDetailsView(option: option, busy: $busy, onDone: { dismiss() })
                }
            }
        }
        .tint(accent)
        .sheet(isPresented: $showInstantIntent) { GoaliathInstantIntentView() }
        .interactiveDismissDisabled(busy)
        .presentationDragIndicator(.visible)
    }

    private func optionTile(_ option: GoaliathTimelineOption) -> some View {
        let color = Color(hex: option.tint)
        return VStack(alignment: .leading, spacing: 10) {
            Image(systemName: option.icon).font(.system(size: 25, weight: .semibold))
                .frame(width: 45, height: 45).background(.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 14))
                .foregroundStyle(color)
            Text(option.title).font(.system(size: 19, weight: .bold, design: .rounded)).foregroundStyle(ink)
            Text(option.subtitle).font(.footnote).foregroundStyle(muted).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack { Spacer(); Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(color) }
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 153, alignment: .leading)
        .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: option.radius))
        .overlay { RoundedRectangle(cornerRadius: option.radius).strokeBorder(color.opacity(0.16), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

enum GoaliathTimelineOption: String, CaseIterable, Identifiable {
    case request, tip, suggestion, goal, activity, tokens
    var id: String { rawValue }
    var title: String {
        switch self {
        case .request: return "Add Request"
        case .tip: return "Add Tip"
        case .suggestion: return "Add Suggestion"
        case .goal: return "Add Goal"
        case .activity: return "Add Activity"
        case .tokens: return "Send/Buy Tokens"
        }
    }
    var subtitle: String {
        switch self {
        case .request: return "Find help, ideas or resources."
        case .tip: return "Share something worth knowing."
        case .suggestion: return "Recommend something to try."
        case .goal: return "Choose your next resolution."
        case .activity: return "Make time for your goals."
        case .tokens: return "Give tokens or top up your wallet."
        }
    }
    var icon: String {
        switch self {
        case .request: return "hand.raised.fill"
        case .tip: return "lightbulb.fill"
        case .suggestion: return "sparkles"
        case .goal: return "target"
        case .activity: return "calendar.badge.plus"
        case .tokens: return "gift.fill"
        }
    }
    var tint: String {
        switch self {
        case .request: return "3676A1"
        case .tip: return "A16B21"
        case .suggestion: return "6556A5"
        case .goal: return "237C59"
        case .activity: return "438477"
        case .tokens: return "A24F86"
        }
    }
    var radius: CGFloat {
        switch self {
        case .request, .activity: return 25
        case .tip, .tokens: return 17
        case .suggestion, .goal: return 30
        }
    }
}


/// Explicit final review before uploading or publishing. Choices are supplied by
/// the creation flow, so a post/suggestion never offers a private audience.
struct GoaliathAudienceReview: View {
    @Binding var scope: TimelineVisibilityScope
    @Binding var area: String
    let choices: [TimelineVisibilityScope]
    var hasAttachments: Bool = false
    var previouslyPublicAttachments: Bool = false
    var extraNotice: String? = nil
    var inheritsAudience: Bool = false
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private var valid: Bool {
        choices.contains(scope) && (!scope.requiresArea || inheritsAudience || (1...160).contains(area.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count))
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Who can see this?") {
                    ForEach(choices) { choice in
                        Button {
                            scope = choice
                        } label: {
                            HStack {
                                Image(systemName: choice.icon)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(choice.title).font(.headline)
                                    Text(choice.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if scope == choice { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color(hex: "526FA5")) }
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(scope == choice ? .isSelected : [])
                    }
                    if scope.requiresArea && !inheritsAudience {
                        TextField(scope == .city ? "Your profile city" : "Your profile area", text: $area)
                    }
                    Text(scope.audienceDescription(area: area)).font(.footnote).foregroundStyle(.secondary)
                }
                if let extraNotice, scope != .privateOnly { Section { Text(extraNotice).font(.footnote) } }
                if hasAttachments {
                    Section {
                        Text(scope == .privateOnly ? "Attachments use private storage. Only authorized viewers can obtain temporary access links." : "Your content stays limited to the selected audience in Goaliath. Attachments use public storage: anyone with a file link can open it, including outside Goaliath.")
                            .font(.footnote).foregroundStyle(.orange)
                        if scope == .privateOnly && previouslyPublicAttachments {
                            Text("Files previously uploaded publicly may remain accessible through old links. This save will use new private uploads.").font(.footnote).foregroundStyle(.orange)
                        }
                    }
                }
                Section {
                    Button("Confirm · \(scope.title)", action: onConfirm)
                        .buttonStyle(.borderedProminent).tint(Color(hex: "526FA5")).disabled(!valid)
                        .frame(maxWidth: .infinity)
                }
            }
            .navigationTitle("Confirm visibility").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Back", action: onCancel) } }
        }
    }
}
