import SwiftUI
import Foundation
import Combine

/// Backend-authoritative data source. Nothing is synthesized from demo data.
@MainActor
final class GoaliathLiveStore: ObservableObject {
    @Published private(set) var readiness: GoaliathReadinessEnvelope?
    private var readinessGeneration = UUID()
    private var readinessLoading = false
    private var readinessWriting = false
    @Published private(set) var profile: UserProfile?
    @Published private(set) var cards: [CardData] = []
    @Published private(set) var nudges: [GoaliathOpportunityNudge] = []
    @Published private(set) var feedPolicyVersion: String?
    @Published private(set) var schedule: [GoaliathScheduleActivity] = []
    @Published private(set) var contributions: [GoaliathContribution] = []
    @Published private(set) var conversations: [GoaliathChatConversation] = []
    @Published private(set) var designDayExamples: [String: GoaliathActivityCatalogItem] = [:]
    @Published private(set) var designDayExampleImages: [String: Data] = [:]
    @Published private(set) var designDayExamplesLoading = false
    private var designDayPrefetchID = UUID()
    @Published private(set) var loading = false
    @Published var errorMessage: String?
    /// True only after explicit selection of the DEBUG sample-data preview.
    @Published private(set) var isPreviewMode = false

    let realtime = GoaliathSocketManager()
    @Published private(set) var realtimeState: GoaliathSocketManager.State = .disconnected
    private var realtimeObservation: AnyCancellable?
    private var syncTask: _Concurrency.Task<Void, Error>?
    private var eventTask: _Concurrency.Task<Void, Never>?
    private var pendingDomains: Set<String> = []
    private var generation = UUID()
    private var realtimeGeneration = UUID()
    private var accountID: String?
    private var dirty = false
    let api: GoaliathAPIClient
    init(api: GoaliathAPIClient) { self.api = api }

    /// Remove prior account content before a new member signs in.
    func clear() {
        stopRealtime()
        generation = UUID(); syncTask?.cancel(); syncTask = nil; dirty = false; accountID = nil
        loading = false
        profile=nil; cards=[]; nudges=[]; feedPolicyVersion=nil; schedule=[]; contributions=[]; conversations=[]
        clearDesignDayExamples()
        readiness = nil; readinessGeneration = UUID(); readinessLoading = false; readinessWriting = false
        errorMessage=nil
        isPreviewMode = false
    }

    #if DEBUG
    /// Signed-in, UI-only escape hatch when /v1/bootstrap is unavailable.
    /// These are conspicuously fake records, never mixed into real accounts.
    func usePreviewData() {
        stopRealtime()
        generation = UUID(); syncTask?.cancel(); syncTask = nil
        clearDesignDayExamples()
        readiness = nil; readinessGeneration = UUID(); readinessLoading = false; readinessWriting = false
        isPreviewMode = true
        profile = GoaliathMenuDemoData.profile
        cards = CardSampleData.cards
        nudges = []
        feedPolicyVersion = nil
        schedule = []
        contributions = GoaliathMenuDemoData.contributions
        conversations = GoaliathMenuDemoData.conversations()
        errorMessage = nil
    }
    #endif

    private func requireLiveData() throws {
        guard !isPreviewMode else {
            throw GoaliathAPIError(status: 0,
                message: "This is a sample-data UI preview. Changes are not saved. Retry the live backend to make changes.")
        }
    }

    /// Root-session lifecycle; sockets never belong to a screen.
    func startRealtime(userID: String) async {
        stopRealtime()
        accountID = userID
        let epoch = generation
        let socketEpoch = realtimeGeneration
        guard !isPreviewMode else { return }
        guard let token = try? await api.bearerToken(), !token.isEmpty else {
            if epoch == generation { await refresh() }; return
        }
        guard epoch == generation, socketEpoch == realtimeGeneration, accountID == userID else { return }
        realtimeObservation = realtime.$state.sink { [weak self] state in self?.realtimeState = state }
        realtime.start(url: api.baseURL, token: token) { [weak self] domains in self?.enqueueRealtime(domains) }
        await refresh()
    }

    func stopRealtime() {
        realtimeGeneration = UUID()
        eventTask?.cancel(); eventTask = nil; pendingDomains.removeAll()
        realtimeObservation?.cancel(); realtimeObservation = nil
        realtime.stop(); realtimeState = .disconnected
    }

    private func enqueueRealtime(_ domains: Set<String>) {
        guard !isPreviewMode, accountID != nil else { return }
        pendingDomains.formUnion(domains)
        guard eventTask == nil else { return }
        let epoch = realtimeGeneration
        eventTask = _Concurrency.Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if self.realtimeGeneration == epoch { self.eventTask = nil } }
            while !self.pendingDomains.isEmpty && !(_Concurrency.Task.isCancelled) {
                do { try await _Concurrency.Task.sleep(for: .milliseconds(150)) } catch { return }
                guard self.realtimeGeneration == epoch else { return }
                let batch = self.pendingDomains; self.pendingDomains.removeAll()
                if !batch.isSubset(of: ["spotter", "spotterChat"]) {
                    // A transient network problem leaves the existing snapshot on screen.
                    do {
                        try await self.synchronize()
                        if self.realtimeGeneration == epoch, self.profile != nil { self.errorMessage = nil }
                    } catch { /* retain last good data */ }
                }
                guard self.realtimeGeneration == epoch, !(_Concurrency.Task.isCancelled) else { return }
                NotificationCenter.default.post(name: .goaliathRealtimeDidChange, object: nil,
                    userInfo: ["domains": batch])
            }
        }
    }

    func refresh() async {
        guard !isPreviewMode else { return }
        let epoch = generation
        do { try await synchronize(); if generation == epoch { errorMessage = nil } }
        catch { if generation == epoch, !(_Concurrency.Task.isCancelled) { errorMessage = error.localizedDescription } }
    }

    /// Serialize all main-store refreshes. A change arriving during a read causes a second read.
    private func synchronize() async throws {
        try requireLiveData()
        dirty = true
        if let syncTask { try await syncTask.value; return }
        let epoch = generation
        let expected = accountID ?? profile?.userId
        let task = _Concurrency.Task<Void, Error> { @MainActor [weak self] in
            guard let self else { return }
            self.loading = self.profile == nil
            defer { if self.generation == epoch { self.loading = false; self.syncTask = nil } }
            while self.dirty {
                self.dirty = false
                guard let token = try await self.api.bearerToken(), self.generation == epoch else { throw CancellationError() }
                let sessionAPI = GoaliathAPIClient(baseURL: self.api.baseURL, bearerToken: { token })
                let snapshot: GoaliathBootstrap = try await sessionAPI.request("v1/bootstrap")
                try _Concurrency.Task<Never, Never>.checkCancellation()
                guard self.generation == epoch, !self.isPreviewMode,
                      expected == nil || snapshot.profile.userId == expected else { throw CancellationError() }
                self.profile = snapshot.profile
                self.cards = GoaliathCardOwnerPolicy.filter(snapshot.feed, userId: snapshot.profile.userId)
                self.feedPolicyVersion = snapshot.cardPolicyVersion
                self.schedule = snapshot.schedule.map(\.activity)
                self.contributions = snapshot.contributions
                self.conversations = snapshot.conversations
                if let response: GoaliathOpportunityNudgesResponse = try? await sessionAPI.request("v1/nudges"),
                   self.generation == epoch, !(_Concurrency.Task.isCancelled) {
                    self.nudges = response.nudges
                }
                guard self.generation == epoch else { throw CancellationError() }
            }
        }
        syncTask = task
        try await task.value
    }

    // Goal picker uses the existing authoritative goal endpoint and socket-backed store.
    func goalCatalog() async throws -> [GoaliathGoalCatalogEntry] {
        try requireLiveData()
        let epoch = generation
        guard let token = try await api.bearerToken(), generation == epoch else { throw CancellationError() }
        let sessionAPI = GoaliathAPIClient(baseURL: api.baseURL, bearerToken: { token })
        let result: GoaliathGoalCatalogResponse = try await sessionAPI.request("v1/goals/catalog")
        guard generation == epoch else { throw CancellationError() }
        return result.goals
    }

    func addPickerGoal(title: String, category: UserGoalCategory, isPublic: Bool) async throws -> UserGoal {
        try requireLiveData()
        let epoch = generation
        guard let viewer = profile?.userId, let token = try await api.bearerToken(), generation == epoch else { throw CancellationError() }
        let sessionAPI = GoaliathAPIClient(baseURL: api.baseURL, bearerToken: { token })
        let result: LiveGoalResult = try await sessionAPI.request("v1/goals", method: "POST",
            body: PickerGoalInput(title: title, category: category.rawValue, isPublic: isPublic))
        guard generation == epoch, profile?.userId == viewer else { throw CancellationError() }
        // Update immediately with the committed server response, then reconcile.
        if var current = profile, !current.goals.contains(where: { $0.id == result.goal.id }) {
            current.goals.insert(result.goal, at: 0)
            profile = current
        }
        _Concurrency.Task { @MainActor [weak self] in
            guard let self, self.generation == epoch else { return }
            try? await self.synchronize()
        }
        return result.goal
    }

    // Composer calls pin the verified session to the operation. A failed refresh after
    // a committed mutation must never be presented as a failed save or gift.
    private func composerSession() async throws -> (api: GoaliathAPIClient, epoch: UUID, viewer: String) {
        try requireLiveData()
        let epoch = generation
        guard let viewer = profile?.userId, let token = try await api.bearerToken(),
              generation == epoch, profile?.userId == viewer else { throw CancellationError() }
        return (GoaliathAPIClient(baseURL: api.baseURL, bearerToken: { token }), epoch, viewer)
    }
    private func checkComposerSession(_ epoch: UUID, _ viewer: String) throws {
        guard generation == epoch, profile?.userId == viewer else { throw CancellationError() }
    }
    private func reconcileComposer(_ epoch: UUID) {
        _Concurrency.Task { @MainActor [weak self] in
            guard let self, self.generation == epoch else { return }
            await self.refresh()
        }
    }
    func addPickerGoals(_ input: [GoaliathGoalSelection]) async throws -> [UserGoal] {
        let session = try await composerSession()
        let result: GoaliathGoalBatchResponse = try await session.api.request("v1/goals/batch", method: "POST", body: GoaliathGoalBatchRequest(goals: input))
        try checkComposerSession(session.epoch, session.viewer)
        if var current = profile {
            let ids = Set(result.goals.map(\.id))
            current.goals.removeAll { ids.contains($0.id) }
            current.goals.insert(contentsOf: result.goals, at: 0)
            profile = current
        }
        reconcileComposer(session.epoch)
        return result.goals
    }
    private func composerPath(_ path: String, query: [URLQueryItem]) -> String {
        var components = URLComponents()
        components.path = path
        components.queryItems = query
        return components.string ?? path
    }
    func composerActivities(kind: String, search: String) async throws -> [GoaliathActivityCatalogItem] {
        let session = try await composerSession()
        let path = composerPath("v1/activity-catalog", query: [.init(name: "kind", value: kind), .init(name: "q", value: search)])
        let response: GoaliathActivityCatalogEnvelope = try await session.api.request(path)
        try checkComposerSession(session.epoch, session.viewer)
        return response.items
    }
    private func clearDesignDayExamples() {
        designDayPrefetchID = UUID()
        designDayExamples = [:]; designDayExampleImages = [:]; designDayExamplesLoading = false
    }

    /// Prefetch at Home entry and foreground return, not only when the planner card appears.
    /// Only authorized catalog records are used; no sample content is invented.
    func prefetchDesignDayExamples(expectedViewer: String) async {
        guard !expectedViewer.isEmpty, profile?.userId == expectedViewer, !isPreviewMode else { return }
        let epoch = generation, request = UUID()
        designDayPrefetchID = request
        // Drop previously authorized previews before revalidating the current audience.
        designDayExamples = [:]; designDayExampleImages = [:]
        designDayExamplesLoading = true
        defer { if designDayPrefetchID == request { designDayExamplesLoading = false } }
        let imageSession = URLSession(configuration: .ephemeral)
        defer { imageSession.invalidateAndCancel() }
        for kind in ["meal", "workout", "task"] {
            guard !_Concurrency.Task.isCancelled, generation == epoch, designDayPrefetchID == request else { return }
            do {
                let items = try await composerActivities(kind: kind, search: "")
                guard !_Concurrency.Task.isCancelled, generation == epoch, profile?.userId == expectedViewer, designDayPrefetchID == request else { return }
                let chosen = items.first { $0.thumbnailURL != nil } ?? items.first
                designDayExamples[kind] = chosen
            } catch { /* One unavailable category must not block the other two. */ }
        }
        for kind in ["meal", "workout", "task"] {
            guard !_Concurrency.Task.isCancelled, generation == epoch, designDayPrefetchID == request else { return }
            do {
                if let url = designDayExamples[kind]?.thumbnailURL {
                    var req = URLRequest(url: url); req.timeoutInterval = 12
                    // Keep private image data only in this account's memory.
                    let (data, response) = try await imageSession.data(for: req)
                    guard !_Concurrency.Task.isCancelled, generation == epoch, designDayPrefetchID == request else { return }
                    if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                       http.mimeType?.hasPrefix("image/") == true, data.count <= 8_000_000 {
                        designDayExampleImages[kind] = data
                    }
                }
            } catch { /* One unavailable category must not block the other two. */ }
        }
    }
    func composerGiftRecipients(search: String) async throws -> [GoaliathGiftRecipient] {
        let session = try await composerSession()
        let path = composerPath("v1/tokens/recipients", query: [.init(name: "q", value: search)])
        let response: GoaliathGiftRecipientsEnvelope = try await session.api.request(path)
        try checkComposerSession(session.epoch, session.viewer)
        return response.members
    }
    /// Upload through the authenticated audience-aware media API. The draft's
    /// member identity must still match before and after each file transfer.
    func composerUploadMedia(fileURL: URL, expectedViewer: String, scope: TimelineVisibilityScope = .everyone) async throws -> (url: String, kind: String) {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let result = try await session.api.uploadMedia(fileURL: fileURL, scope: Self.scope(scope))
        try checkComposerSession(session.epoch, session.viewer)
        return result
    }
    /// Renew a private media URL against its actual record access, not possession of a URL.
    func resolveMemberMedia(_ url: String, expectedViewer: String) async throws -> String {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let response: GoaliathResolvedMedia = try await session.api.request("v1/media/resolve", method: "POST", body: ["url": url])
        try checkComposerSession(session.epoch, session.viewer)
        return response.url
    }
    func composerCreatePost(_ body: GoaliathComposerPostInput, expectedViewer: String? = nil) async throws {
        let session = try await composerSession()
        guard expectedViewer == nil || expectedViewer == session.viewer else { throw CancellationError() }
        let _: LivePostResult = try await session.api.request("v1/posts", method: "POST", body: body)
        try checkComposerSession(session.epoch, session.viewer)
        reconcileComposer(session.epoch)
    }
    func composerCreateSuggestion(_ body: GoaliathComposerSuggestionInput, expectedViewer: String? = nil) async throws {
        let session = try await composerSession()
        guard expectedViewer == nil || expectedViewer == session.viewer else { throw CancellationError() }
        let _: GoaliathComposerSuggestionResult = try await session.api.request("v1/suggestions", method: "POST", body: body)
        try checkComposerSession(session.epoch, session.viewer)
        reconcileComposer(session.epoch)
    }
    func composerCreateActivity(_ body: GoaliathComposerScheduleInput, expectedViewer: String? = nil) async throws {
        let session = try await composerSession()
        guard expectedViewer == nil || expectedViewer == session.viewer else { throw CancellationError() }
        let path = body.sourceId == nil ? "v1/timeline" : "v1/suggestions/schedule"
        let response: LiveCreatedActivity = try await session.api.request(path, method: "POST", body: body)
        try checkComposerSession(session.epoch, session.viewer)
        let item = response.activity.activity
        if !schedule.contains(where: { $0.id == item.id }) { schedule.append(item) }
        reconcileComposer(session.epoch)
    }
    /// Only the server chooses the next useful decision; no client-side prediction.
    func refreshReadiness() async {
        guard !isPreviewMode, profile != nil, !readinessLoading, !readinessWriting else { return }
        let revision = readinessGeneration
        readinessLoading = true
        defer { if revision == readinessGeneration { readinessLoading = false } }
        do {
            let session = try await composerSession()
            let path = composerPath("v1/activity-readiness", query: [.init(name: "timeZone", value: TimeZone.current.identifier)])
            let response: GoaliathReadinessEnvelope = try await session.api.request(path)
            try checkComposerSession(session.epoch, session.viewer)
            guard revision == readinessGeneration, !(_Concurrency.Task.isCancelled) else { return }
            if readiness != response { readiness = response }
        } catch {
            // Do not show an old, potentially inappropriate decision after a failed refresh.
            if revision == readinessGeneration, !(_Concurrency.Task.isCancelled) { readiness = nil }
        }
    }
    func sendReadinessAction(_ body: GoaliathReadinessAction) async throws {
        guard !readinessWriting else { throw CancellationError() }
        let session = try await composerSession()
        readinessGeneration = UUID(); readinessLoading = false; readinessWriting = true
        let revision = readinessGeneration
        do {
            let _: GoaliathReadinessActionResult = try await session.api.request("v1/activity-readiness/action", method: "POST", body: body)
            try checkComposerSession(session.epoch, session.viewer)
            guard revision == readinessGeneration else { throw CancellationError() }
            readinessWriting = false
            // Refresh independently: a failed read does not turn a successful write into a failure.
            await refreshReadiness()
            reconcileComposer(session.epoch)
        } catch {
            if revision == readinessGeneration { readinessWriting = false }
            throw error
        }
    }

    func dayPlanContext(day: Date, expectedViewer: String) async throws -> [GoaliathDayContextItem] {
        let session = try await composerSession()
        guard expectedViewer == session.viewer, let interval = Calendar.current.dateInterval(of: .day, for: day) else { throw CancellationError() }
        let formatter = ISO8601DateFormatter()
        let path = composerPath("v1/day-plan", query: [.init(name: "from", value: formatter.string(from: interval.start)), .init(name: "to", value: formatter.string(from: interval.end))])
        let result: GoaliathDayContextEnvelope = try await session.api.request(path)
        try checkComposerSession(session.epoch, session.viewer)
        return result.activities
    }
    func confirmDayPlan(_ batch: GoaliathDayPlanBatch, expectedViewer: String) async throws -> [GoaliathScheduleActivity] {
        let session = try await composerSession()
        guard expectedViewer == session.viewer else { throw CancellationError() }
        let result: LiveActivitiesEnvelope = try await session.api.request("v1/day-plan/confirm", method: "POST", body: batch)
        try checkComposerSession(session.epoch, session.viewer)
        let activities = result.activities.map(\.activity)
        for item in activities where item.status.isShownOnDailySchedule {
            if let index = schedule.firstIndex(where: { $0.id == item.id }) { schedule[index] = item }
            else { schedule.append(item) }
        }
        reconcileComposer(session.epoch)
        return activities
    }

    /// Fetch the selected civil day, not the limited bootstrap schedule snapshot.
    func designDayActivities(day: Date, expectedViewer: String) async throws -> [GoaliathScheduleActivity] {
        let session = try await composerSession()
        guard expectedViewer == session.viewer,
              let interval = Calendar.current.dateInterval(of: .day, for: day) else { throw CancellationError() }
        let formatter = ISO8601DateFormatter()
        var components = URLComponents()
        components.path = "v1/timeline"
        components.queryItems = [URLQueryItem(name: "from", value: formatter.string(from: interval.start)),
                                 URLQueryItem(name: "to", value: formatter.string(from: interval.end))]
        guard let path = components.string else { throw CancellationError() }
        let response: LiveActivitiesEnvelope = try await session.api.request(path)
        try checkComposerSession(session.epoch, session.viewer)
        return response.activities.map(\.activity)
    }

    /// Same timeline endpoint as Add to Timeline; return the committed record immediately.
    func designDayCreate(_ body: GoaliathComposerScheduleInput, expectedViewer: String) async throws -> GoaliathScheduleActivity {
        let session = try await composerSession()
        guard expectedViewer == session.viewer else { throw CancellationError() }
        let path = body.sourceId == nil ? "v1/timeline" : "v1/suggestions/schedule"
        let response: LiveCreatedActivity = try await session.api.request(path, method: "POST", body: body)
        try checkComposerSession(session.epoch, session.viewer)
        let item = response.activity.activity
        if !schedule.contains(where: { $0.id == item.id }) { schedule.append(item) }
        reconcileComposer(session.epoch)
        return item
    }

    func composerBookSpotter(_ body: SpotterBookRequest, key: String) async throws -> SpotterBookResponse {
        let session = try await composerSession()
        let response: SpotterBookResponse = try await session.api.request("v1/spotter/book", method: "POST", body: body, idempotencyKey: key)
        try checkComposerSession(session.epoch, session.viewer)
        let item = response.activity.activity
        if !schedule.contains(where: { $0.id == item.id }) { schedule.append(item) }
        reconcileComposer(session.epoch)
        return response
    }
    func composerSendGift(_ body: GoaliathComposerGiftInput, key: String) async throws -> LiveGiftResult {
        let session = try await composerSession()
        let result: LiveGiftResult = try await session.api.request("v1/tokens/gifts", method: "POST", body: body, idempotencyKey: key)
        try checkComposerSession(session.epoch, session.viewer)
        // Refresh balance without predicting debits or credits from local state.
        reconcileComposer(session.epoch)
        return result
    }

    func refreshSchedule() async throws { try await synchronize() }
    func setActivityStatus(_ item: GoaliathScheduleActivity, to status: TimelineScheduleStatus) async throws {
        try requireLiveData()
        let body = ["status": status.rawValue]
        let _: LiveActivityEnvelope = try await api.request("v1/timeline/\(item.id)/status", method: "PATCH", body: body)
        try await refreshSchedule()
    }
    func refreshFeed() async throws { try await synchronize() }
    func refreshNudges() async { try? await synchronize() }

    /// Send SwiftUI FormResponse as [itemId: String] to its assigned questionnaire.
    /// The server checks assignment, field validation, and duplicate submissions.
    func submitQuestionnaire(_ response: FormResponse) async throws {
        try requireLiveData()
        guard UUID(uuidString: response.formDataId) != nil else {
            throw GoaliathAPIError(status: 400, message: "Invalid questionnaire identifier")
        }
        let _: QuestionnaireSubmitEnvelope = try await api.request(
            "v1/questionnaires/\(response.formDataId)/responses",
            method: "POST",
            body: QuestionnaireAnswersEnvelope(answers: response.answers)
        )
        try await refreshFeed()
    }
    func refreshProfile() async throws {
        try await synchronize()
    }

    /// Persist the onboarding decision on the authenticated application profile.
    func completeProfilePictureOnboarding(_ selection: ProfilePictureSelection) async throws {
        try requireLiveData()
        guard let userID = profile?.userId,
              let token = try await api.bearerToken(), !token.isEmpty else {
            throw GoaliathAPIError(status: 401, message: "Please sign in again.")
        }
        // Use the same session for upload and save, even if the Keychain changes.
        let sessionAPI = GoaliathAPIClient(baseURL: api.baseURL, bearerToken: { token })
        var body: [String: String]
        switch selection {
        case .photo(let data):
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
            defer { try? FileManager.default.removeItem(at: file) }
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            let uploaded = try await sessionAPI.uploadMedia(fileURL: file)
            guard uploaded.kind == "image" else {
                throw GoaliathAPIError(status: 415, message: "Choose an image for your profile.")
            }
            body = ["profilePictureKind": "photo", "userImageURL": uploaded.url]
        case .avatar(let avatar):
            body = ["profilePictureKind": "avatar", "avatarID": avatar.id]
        case .initials:
            body = ["profilePictureKind": "initials"]
        }
        try _Concurrency.Task<Never, Never>.checkCancellation()
        guard profile?.userId == userID,
              try await api.bearerToken() == token else {
            throw GoaliathAPIError(status: 401, message: "Your session changed. Please try again.")
        }
        let result: LiveProfileEnvelope = try await sessionAPI.request(
            "v1/profile/picture", method: "PATCH", body: body
        )
        try _Concurrency.Task<Never, Never>.checkCancellation()
        guard result.profile.userId == userID,
              profile?.userId == userID,
              try await api.bearerToken() == token else {
            throw GoaliathAPIError(status: 401, message: "Your session changed. Please try again.")
        }
        guard result.profile.profilePictureOnboardingCompleted == true else {
            throw GoaliathAPIError(status: 0, message: "Profile setup was not confirmed by the server.")
        }
        profile = result.profile
    }

    /// Routes an existing AddToTimelineSheet draft to the correct server API.
    /// Never turns a gift label into a token transfer: gifting needs a recipient/amount.
    func publish(_ draft: TimelineCreationDraft) async throws {
        try requireLiveData()
        if [.request, .tip, .connection, .learning, .shopping, .place].contains(draft.kind), draft.visibilityScope == .privateOnly {
            throw GoaliathAPIError(status: 400, message: "Posts require My Network, Local Area, City or Everyone. Review visibility before publishing.")
        }
        var media = GoaliathMediaLinks(image_urls: draft.image_urls, video_urls: draft.video_urls, gif_urls: draft.gif_urls)
        if !draft.attachments.isEmpty {
            guard [.activity, .meal, .workout, .task, .request, .tip, .connection, .learning, .shopping, .place].contains(draft.kind) else {
                throw GoaliathAPIError(status: 400, message: "Uploads are not supported for this item type")
            }
            for attachment in draft.attachments {
                let file = try GoaliathTimelineStore.attachmentURL(attachment, draftID: draft.id)
                let uploaded = try await api.uploadMedia(fileURL: file, scope: Self.scope(draft.visibilityScope))
                switch uploaded.kind {
                case "image": media.image_urls.append(uploaded.url)
                case "gif": media.gif_urls.append(uploaded.url)
                case "video": media.video_urls.append(uploaded.url)
                default: throw GoaliathAPIError(status: 500, message: "Unsupported upload response")
                }
            }
        }
        guard media.total <= 12, media.image_urls.count <= 8, media.video_urls.count <= 8, media.gif_urls.count <= 8 else {
            throw GoaliathAPIError(status: 400, message: "Maximum 12 media attachments (8 per type)")
        }
        let visibility = Self.scope(draft.visibilityScope)
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.kind == .workout, let offeringID = draft.spotterOfferingId {
            guard draft.attachments.isEmpty else {
                throw GoaliathAPIError(status: 400, message: "Spotter sessions use the trainer's own media.")
            }
            let result: SpotterBookResponse = try await api.request(
                "v1/spotter/book", method: "POST",
                body: SpotterBookRequest(offeringId: offeringID, startsAt: draft.startsAt, endsAt: draft.expiresAt),
                idempotencyKey: draft.id.uuidString
            )
            _ = result.booking
            try await refreshSchedule()
            return
        }
        switch draft.kind {
        case .activity, .meal, .workout, .task:
            var body = CreateLiveSchedule(kind: draft.kind.rawValue, title: title,
                details: draft.description, startsAt: draft.startsAt,
                endsAt: draft.expiresAt, scope: visibility, areaName: draft.visibilityArea, location: draft.location)
            body.image_urls = media.image_urls; body.video_urls = media.video_urls; body.gif_urls = media.gif_urls
            let _: LiveCreatedActivity = try await api.request("v1/timeline", method: "POST", body: body)
            try await refreshSchedule()
        case .request, .tip:
            var body = CreateLivePost(type: draft.kind.rawValue, subject: title, body: draft.description,
                scope: visibility, areaName: draft.visibilityArea, expiresAt: draft.expiresAt)
            body.image_urls = media.image_urls; body.video_urls = media.video_urls; body.gif_urls = media.gif_urls
            let _: LivePostResult = try await api.request("v1/posts", method: "POST", body: body)
            try await refreshFeed()
            let c: LiveContributionsEnvelope = try await api.request("v1/contributions")
            contributions = c.contributions
        case .goal:
            // V1 goals support only owner-private or public. Reject narrower
            // audiences rather than silently publishing a city/network goal globally.
            guard visibility == "private" || visibility == "everyone" else {
                throw GoaliathAPIError(status: 0,
                    message: "Goal sharing currently supports Private or Everyone. Choose one of those audiences before publishing.")
            }
            let body = CreateLiveGoal(title: title, description: draft.description,
                category: "personal", targetDate: draft.expiresAt, isPublic: visibility == "everyone")
            let _: LiveGoalResult = try await api.request("v1/goals", method: "POST", body: body)
            try await refreshProfile()
        case .connection, .learning, .shopping, .place:
            // An intent/search is not a scheduled activity. This publishes it as a request.
            var body = CreateLivePost(type: "request", subject: title, body: draft.description,
                scope: visibility, areaName: draft.visibilityArea, expiresAt: draft.expiresAt)
            body.image_urls = media.image_urls; body.video_urls = media.video_urls; body.gif_urls = media.gif_urls
            let _: LivePostResult = try await api.request("v1/posts", method: "POST", body: body)
            try await refreshFeed()
        case .gift:
            throw GoaliathAPIError(status: 0, message: "Choose a recipient and a token amount in the Send Gift flow before transferring tokens.")
        }
    }
    func conversationEntries(_ id: String) async throws -> [GoaliathConversationEntry] {
        try requireLiveData()
        let result: LiveMessagesEnvelope = try await api.request("v1/conversations/\(id)/messages")
        let member = conversations.first(where: {$0.id == id})
        let mine = profile?.userId ?? ""
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return result.messages.map { m in
            GoaliathConversationEntry(messageId: m.id, conversationId: id, senderId: m.senderId,
                senderName: m.senderId == mine ? (profile?.firstName ?? "You") : (member?.participantName ?? "Member"),
                text: m.body, createdAt: iso.string(from: m.sentAt), imageURLs: m.image_urls ?? [])
        }
    }
    func handleConversationAction(_ action: GoaliathConversationAction) async throws {
        try requireLiveData()
        switch action {
        case .markRead(_, let conversationId):
            let _: LiveReadResult = try await api.request("v1/conversations/\(conversationId)/read", method:"POST")
        case .reply(let conversationId, let text):
            let _: LiveCreatedMessage = try await api.request("v1/conversations/\(conversationId)/messages",
                method: "POST", body: ChatReplyBody(body: text))
        }
        let result: LiveConversationsEnvelope = try await api.request("v1/conversations")
        conversations = result.conversations
        try await refreshFeed()
    }
    func stopSharingActivity(id: String) async throws {
        try requireLiveData()
        let session = try await composerSession()
        let response: LiveActivityEnvelope = try await session.api.request("v1/timeline/\(id)/visibility", method: "PATCH", body: ["scope": "private"])
        try checkComposerSession(session.epoch, session.viewer)
        if let index = schedule.firstIndex(where: { $0.id == id }) { schedule[index] = response.activity.activity }
        reconcileComposer(session.epoch)
    }
    func editActivity(id: String, title: String, details: String, startsAt: Date, endsAt: Date?, location: String) async throws {
        try requireLiveData()
        let _: LiveActivityEnvelope = try await api.request("v1/timeline/\(id)", method: "PATCH",
            body: EditLiveActivity(title: title, details: details, startsAt: startsAt, endsAt: endsAt, location: location))
        try await refreshSchedule()
        try await refreshFeed()
    }
    func editSharedActivity(id: String, title: String, details: String, startsAt: Date,
                            endsAt: Date?, location: String) async throws {
        try requireLiveData()
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "HH:mm"
        let _: UpdateLiveSharedActivityResponse = try await api.request("v1/content/\(id)/activity", method: "PATCH",
            body: EditLiveSharedActivity(title: title, description: details,
                 date: day.string(from: startsAt), startTime: time.string(from: startsAt),
                 endTime: endsAt.map { time.string(from: $0) } ?? "", location: location))
        try await refreshFeed()
    }
    func editPost(id: String, subject: String, body: String, expiresAt: Date?) async throws {
        try requireLiveData()
        let _: LivePostResult = try await api.request("v1/posts/\(id)", method: "PATCH",
            body: EditLivePost(subject: subject, body: body, expiresAt: expiresAt))
        try await refreshFeed()
    }
    func endPost(id: String) async throws {
        try requireLiveData()
        let _: EndLivePostResponse = try await api.request("v1/posts/\(id)/end", method: "POST")
        try await refreshFeed()
    }
    func markOwnerPostUpdateRead(id: String) async throws {
        try requireLiveData()
        let _: ReadLivePostUpdateResponse = try await api.request("v1/posts/\(id)/updates/read", method: "POST")
        // Intentionally do not refresh immediately: keep the opened card visible.
    }
    func updateSuggestion(_ kind: GoaliathSuggestionKind, id: String, title: String,
                          description: String, media: GoaliathMediaLinks) async throws {
        try requireLiveData()
        let _: UpdateLiveSuggestionResponse = try await api.request("v1/suggestions/\(id)", method: "PATCH",
            body: EditLiveSuggestion(title: title, description: description, media: media))
        try await refreshFeed()
    }
    static func scope(_ s: TimelineVisibilityScope) -> String {
        switch s {
        case .privateOnly: return "private"
        case .connections: return "myNetwork"
        case .localArea: return "localArea"
        case .city: return "city"
        case .everyone: return "everyone"
        }
    }
    func sendGift(to receiver: String, count: Int, note: String) async throws {
        try requireLiveData()
        let body = CreateLiveGift(receiverId: receiver, tokenCount: count, message: note)
        let _: LiveGiftResult = try await api.request("v1/tokens/gifts", method: "POST", body: body,
                                                  idempotencyKey: UUID().uuidString)
        try await refreshProfile()
    }
    func postReply(_ body: String, postId: String, media: GoaliathMediaLinks = GoaliathMediaLinks(), parentReplyId: String? = nil) async throws {
        try requireLiveData()
        let _: LiveReplyResult = try await api.request(
            "v1/posts/\(postId)/replies", method: "POST",
            body: GoaliathMessageWithMedia(body: body, media: media, parentReplyId: parentReplyId))
    }
    func replies(postId: String) async throws -> [RequestPostReply] {
        if isPreviewMode { return [] }
        let result: LiveRepliesEnvelope = try await api.request("v1/posts/\(postId)/replies")
        return result.replies
    }
    func suggestionResponses(contentId: String) async throws -> [GoaliathSuggestionResponse] {
        if isPreviewMode { return [] }
        let result: LiveSuggestionResponsesEnvelope = try await api.request("v1/suggestions/\(contentId)/responses")
        return result.responses
    }
    func respondToSuggestion(contentId: String, text: String) async throws {
        try requireLiveData()
        let _: LiveSuggestionResponseEnvelope = try await api.request(
            "v1/suggestions/\(contentId)/responses", method: "POST", body: ["body": text])
        try await refreshFeed()
    }
    func createInstantIntent(text: String, expectedViewer: String) async throws -> GoaliathInstantCreated.Intent {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let created: GoaliathInstantCreated = try await session.api.request("v1/intents", method: "POST",
            body: GoaliathInstantInput(text: text, expiresAt: Date().addingTimeInterval(86400)))
        try checkComposerSession(session.epoch, session.viewer)
        return created.intent
    }

    func instantIntentMatches(id: String, expectedViewer: String) async throws -> GoaliathInstantSearchResult {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let result: GoaliathInstantSearchResult = try await session.api.request("v1/intents/\(id)/matches")
        try checkComposerSession(session.epoch, session.viewer)
        return result
    }

    func instantIntentConnect(memberID: String, expectedViewer: String) async throws {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let _: GoaliathInstantConnectionResponse = try await session.api.request("v1/connections/request", method: "POST", body: ["memberId": memberID])
        try checkComposerSession(session.epoch, session.viewer)
        reconcileComposer(session.epoch)
    }

    func networkPage(mode: String, query: String = "", offset: Int = 0, expectedViewer: String) async throws -> GoaliathNetworkPage {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        var components = URLComponents()
        components.path = "v1/network"
        components.queryItems = [.init(name: "mode", value: mode), .init(name: "q", value: query), .init(name: "offset", value: String(offset))]
        let result: GoaliathNetworkPage = try await session.api.request(components.string ?? "v1/network")
        try checkComposerSession(session.epoch, session.viewer)
        return result
    }
    func networkMember(id: String, expectedViewer: String) async throws -> GoaliathNetworkMember? {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        var components = URLComponents()
        components.path = "v1/network/member"
        components.queryItems = [.init(name: "memberId", value: id)]
        let result: GoaliathNetworkMemberEnvelope = try await session.api.request(components.string ?? "v1/network/member")
        try checkComposerSession(session.epoch, session.viewer)
        return result.member
    }
    func changeNetworkConnection(id: String, action: GoaliathNetworkAction, expectedViewer: String) async throws -> GoaliathNetworkMutation {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let result: GoaliathNetworkMutation
        if action == .request {
            result = try await session.api.request("v1/connections/request", method: "POST", body: ["memberId": id])
        } else {
            // Encode a single path component; never interpolate an unchecked route.
            var allowed = CharacterSet.alphanumerics
            allowed.insert(charactersIn: "-._~")
            guard let encoded = id.addingPercentEncoding(withAllowedCharacters: allowed), id != ".", id != ".." else { throw CancellationError() }
            result = try await session.api.request("v1/connections/\(encoded)/\(action.rawValue)", method: "POST")
        }
        try checkComposerSession(session.epoch, session.viewer)
        reconcileComposer(session.epoch)
        return result
    }
    func networkSettings(expectedViewer: String) async throws -> GoaliathNetworkSettings {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let result: GoaliathNetworkSettings = try await session.api.request("v1/network/settings")
        try checkComposerSession(session.epoch, session.viewer)
        return result
    }
    func saveNetworkSettings(_ settings: GoaliathNetworkSettings, expectedViewer: String) async throws {
        let session = try await composerSession()
        guard session.viewer == expectedViewer else { throw CancellationError() }
        let _: LiveProfileEnvelope = try await session.api.request("v1/profile", method: "PATCH", body: GoaliathNetworkPreferences(discoverable: settings.discoverable, visibility: settings.visibility, acceptsRequests: settings.acceptsRequests, goalNetworkEnabled: settings.goalNetworkEnabled))
        try checkComposerSession(session.epoch, session.viewer)
        reconcileComposer(session.epoch)
    }

    func loadMatches(for intentID: String) async throws -> [LiveMatch] {
        if isPreviewMode { return [] }
        let result: LiveMatchesEnvelope = try await api.request("v1/intents/\(intentID)/matches")
        return result.matches
    }
}

struct LiveReplyResult: Decodable { let reply: RequestPostReply }
private struct ChatReplyBody: Encodable { let body: String }
private struct EditLiveActivity: Encodable {
    let title: String
    let details: String
    let startsAt: Date
    let endsAt: Date?
    let location: String
    private enum CodingKeys: String, CodingKey { case title, details, startsAt, endsAt, location }
    func encode(to encoder: Encoder) throws {
        var c=encoder.container(keyedBy:CodingKeys.self)
        try c.encode(title, forKey:.title)
        try c.encode(details, forKey:.details)
        try c.encode(startsAt, forKey:.startsAt)
        if let endsAt { try c.encode(endsAt, forKey:.endsAt) }
        else { try c.encodeNil(forKey:.endsAt) }
        try c.encode(location, forKey:.location)
    }
}
private struct EditLiveSharedActivity: Encodable {
    let title: String
    let description: String
    let date: String
    let startTime: String
    let endTime: String
    let location: String
}
private struct UpdateLiveSharedActivityResponse: Decodable {
    let activity: Updated
    struct Updated: Decodable { let id: String; let title: String }
}
private struct EditLivePost: Encodable {
    let subject: String
    let body: String
    let expiresAt: Date?
    private enum CodingKeys: String, CodingKey { case subject, body, expiresAt }
    // Clearing expiration must encode an explicit JSON null (the default
    // synthesized Encodable would omit nil, leaving the old expiration in place).
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(subject, forKey: .subject)
        try c.encode(body, forKey: .body)
        if let expiresAt { try c.encode(expiresAt, forKey: .expiresAt) }
        else { try c.encodeNil(forKey: .expiresAt) }
    }
}
private struct EndLivePostResponse: Decodable { let ended: Bool }
private struct ReadLivePostUpdateResponse: Decodable { let read: Bool }
private struct UpdateLiveSuggestionResponse: Decodable {
    let suggestion: UpdatedSuggestion
    struct UpdatedSuggestion: Decodable { let id: String; let kind: String; let title: String }
}
private struct EditLiveSuggestion: Encodable {
    let title: String
    let description: String
    let image_urls: [String]
    let video_urls: [String]
    let gif_urls: [String]
    init(title: String, description: String, media: GoaliathMediaLinks) {
        self.title=title;self.description=description
        image_urls=media.image_urls;video_urls=media.video_urls;gif_urls=media.gif_urls
    }
}
private struct CreateLiveSchedule: Encodable {
    let kind, title, details: String
    let startsAt: Date
    let endsAt: Date?
    let scope: String
    let areaName: String?
    var location: String? = nil
    var image_urls: [String] = []
    var video_urls: [String] = []
    var gif_urls: [String] = []
}
private struct CreateLivePost: Encodable {
    let type, subject, body, scope: String
    let areaName: String?
    let expiresAt: Date?
    var image_urls: [String] = []
    var video_urls: [String] = []
    var gif_urls: [String] = []
}
private struct GoaliathMessageWithMedia: Encodable {
    let body: String
    let image_urls: [String]
    let video_urls: [String]
    let gif_urls: [String]
    let parentReplyId: String?
    init(body: String, media: GoaliathMediaLinks, parentReplyId: String? = nil) {
        self.body = body
        self.image_urls = media.image_urls
        self.video_urls = media.video_urls
        self.gif_urls = media.gif_urls
        self.parentReplyId = parentReplyId
    }
}
private struct CreateLiveGoal: Encodable {
    let title, description, category: String
    let targetDate: Date?
    let isPublic: Bool
}
private struct CreateLiveGift: Encodable {
    let receiverId: String
    let tokenCount: Int
    let message: String
}

private struct LiveActionAcknowledgement: Decodable {
    let dismissed: Bool?
    let reported: Bool?
    let saved: Bool?
}
extension GoaliathLiveStore {
    func dismissPost(_ postId: String) async throws {
        try requireLiveData()
        let _: LiveActionAcknowledgement = try await api.request("v1/posts/\(postId)/dismiss", method: "POST", body: [String:String]())
        try await refreshFeed()
    }
    func reportPost(_ postId: String, reason: String, notes: String) async throws {
        try requireLiveData()
        let _: LiveActionAcknowledgement = try await api.request("v1/posts/\(postId)/report",method:"POST",body:["reason":reason,"notes":notes])
        try await refreshFeed()
    }
    func savePost(_ postId: String) async throws {
        try requireLiveData()
        let _: LiveActionAcknowledgement = try await api.request("v1/posts/\(postId)/save",method:"POST",body:[String:String]())
        try await refreshFeed()
    }
    func scheduleTip(_ postId: String, title: String, at date: Date) async throws {
        try requireLiveData()
        // Tip reminder is a private task with link in details. It does not duplicate
        // a meal/workout automatically: those require their typed scheduling views.
        let body = CreateLiveSchedule(kind:"task",title:title,details:"Follow up on tip \(postId)",
                                      startsAt:date,endsAt:nil,scope:"private",areaName:nil)
        let _: LiveCreatedActivity = try await api.request("v1/timeline",method:"POST",body:body)
        try await refreshSchedule()
    }
}

private struct LiveThanksResult: Decodable { let thanked: Bool; let replayed: Bool }
private struct LiveSuggestionIgnored: Decodable { let ignored: Bool }
private struct LiveCommentAdded: Decodable { let commentId: String }
private struct LiveReactionAdded: Decodable { let reacted: Bool }
extension GoaliathLiveStore {
    func thankGifter(_ giftId: String, text: String) async throws {
        try requireLiveData()
        let _: LiveThanksResult = try await api.request("v1/gifts/\(giftId)/thank", method:"POST", body:["message":text])
    }
    func reactToStatus(memberId: String, statusDate: String, emoji: String) async throws {
        try requireLiveData()
        let _: LiveReactionAdded = try await api.request("v1/statuses/member/\(memberId)/react", method:"POST",body:["statusDate":statusDate,"emoji":emoji])
    }
    func commentOnStatus(memberId: String, statusDate: String, text: String) async throws {
        try requireLiveData()
        let _: LiveCommentAdded = try await api.request("v1/statuses/member/\(memberId)/comments",method:"POST",body:["statusDate":statusDate,"body":text])
    }
    func addSuggestionToSchedule(_ kind: GoaliathSuggestionKind, sourceId: String, at: Date) async throws {
        try requireLiveData()
        let body = CreateSuggestionSchedule(kind:kind.rawValue,sourceId:sourceId,startsAt:at)
        let _: LiveCreatedActivity = try await api.request("v1/suggestions/schedule",method:"POST",body:body)
        try await refreshSchedule()
    }
    func ignoreSuggestion(_ kind: GoaliathSuggestionKind, sourceId: String) async throws {
        try requireLiveData()
        let _: LiveSuggestionIgnored = try await api.request("v1/suggestions/ignore",method:"POST",
            body:["kind":kind.rawValue,"sourceId":sourceId])
        try await refreshFeed()
    }
}
private struct CreateSuggestionSchedule: Encodable {
    let kind: String
    let sourceId: String
    let startsAt: Date
}

// Dedicated Codable envelopes so no global [String: Any] encoding is required.
private struct QuestionnaireAnswersEnvelope: Encodable { let answers: [String: String] }
private struct QuestionnaireSubmitEnvelope: Decodable { let responseId: String }

private struct LiveSuggestionResponsesEnvelope: Decodable {
    let responses: [GoaliathSuggestionResponse]
}
private struct LiveSuggestionResponseEnvelope: Decodable {
    let response: GoaliathSuggestionResponse
}

private struct PickerGoalInput: Encodable {
    let title: String
    let category: String
    let isPublic: Bool
    let description = ""
    let targetValue = 1
    let currentValue = 0
    let unit = "goal"
    let preventDuplicate = true
}
