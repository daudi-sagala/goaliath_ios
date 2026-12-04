import SwiftUI
import Combine

/// Home with readiness and activity pins, plus rotating discovery cards.
@MainActor
struct HomeView: View {
    var geometry: GeometryProxy
    var cardData: [CardData] = []

    /// Supply your authoritative schedule here when available; otherwise local
    /// drafts saved by AddToTimelineSheet are loaded automatically.
    var scheduleActivities: [GoaliathScheduleActivity]? = nil
    /// For server-supplied activities, mutate the backend and then refresh
    /// scheduleActivities; this view does not pretend the remote write succeeded.
    var onSetScheduleStatus: ((GoaliathScheduleActivity, TimelineScheduleStatus) -> Void)? = nil
    var onOpenScheduleActivity: ((GoaliathScheduleActivity) -> Void)? = nil
    /// Passed by MainView. Optional so standalone SwiftUI previews still compile.
    var onSignOut: (() -> Void)? = nil

    @Environment(\.scenePhase) private var scenePhase
    @State private var cardGroupIndex = 0
    @State private var slideDirection: TileSlideDirection = .next
    @State private var localDrafts: [TimelineCreationDraft] = []
    @State private var pinnedID: String?
    @State private var openedPinnedActivity: GoaliathScheduleActivity?
    @State private var now = Date()
    @State private var scheduleError: String?

    @State private var showSchedule = false
    @State private var showMenu = false
    @State private var showSignOutConfirmation = false
    @State private var showGoals = false
    @State private var activeMenuDestination: GoaliathMenuDestination?
    @StateObject private var demoChats = GoaliathChatStore(currentUserId: "", conversations: [])
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var selectedCard: CardData = GoaliathLiveEmptyCard.placeholder
    @State private var markedOwnerPostIDs: Set<String> = []
    @State private var openedOwnerResponseID: String?
    @State private var hasSelectedCard = false

    private let background = Color(red: 0.929, green: 0.965, blue: 0.976)
    private let primary = Color(red: 0.149, green: 0.231, blue: 0.333)
    private let secondary = Color(red: 0.388, green: 0.490, blue: 0.569)
    private let accent = Color(red: 0.322, green: 0.435, blue: 0.647)

    private let cardRotationTimer = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    private var schedule: [GoaliathScheduleActivity] {
        if let scheduleActivities { return scheduleActivities }
        var activities: [GoaliathScheduleActivity] = []
        for draft in localDrafts {
            if let activity = GoaliathScheduleActivity(localDraft: draft) {
                activities.append(activity)
            }
        }
        return activities
    }

    private var pinnedActivity: GoaliathScheduleActivity? {
        guard let pinnedID else { return nil }
        return schedule.first(where: { $0.id == pinnedID })
    }

    private var goalResolutionCards: [CardData] {
        guard let profile = live.profile, !profile.userId.isEmpty else { return [] }
        let next = UserDefaults.standard.object(forKey: GoaliathGoalResolutionPolicy.key(for: profile.userId)) as? Date
        guard GoaliathGoalResolutionPolicy.isDue(activeCount: profile.activeGoals.count, next: next, now: now) else { return [] }
        return [GoaliathGoalResolutionCard.card]
    }

    private func finishGoalResolutionCard() {
        guard let id = live.profile?.userId else { return }
        let time = Date()
        UserDefaults.standard.set(time.addingTimeInterval(GoaliathGoalResolutionPolicy.interval), forKey: GoaliathGoalResolutionPolicy.key(for: id))
        now = time
        if selectedCard.cardDataTypeId == GoaliathGoalResolutionCard.type {
            cardGroupIndex = 0
            selectedCard = allowedCards.first ?? GoaliathLiveEmptyCard.placeholder
        } else if let index = rotatingPool.firstIndex(where: { $0.cardDataId == selectedCard.cardDataId }) {
            cardGroupIndex = index / discoverySlotCount
        }
    }

    private var goalResolutionIsDue: Bool { !goalResolutionCards.isEmpty }

    private var readinessPinned: Bool { !readinessCards.isEmpty }
    private var readinessCards: [CardData] {
        guard !live.isPreviewMode, live.profile != nil else { return [] }
        if let prompt = live.readiness?.card { return [prompt.card] }
        // A failed request must not be confused with a valid null recommendation.
        if live.readinessError != nil { return [GoaliathReadinessPrompt.fallbackCard] }
        if live.readiness == nil && !hasUpcomingCommitment { return [GoaliathReadinessPrompt.fallbackCard] }
        if (live.readiness?.reason == "no_candidate" || live.readiness?.reason == nil), live.readiness?.confirmedCount == 0, !hasUpcomingCommitment {
            return [GoaliathReadinessPrompt.fallbackCard]
        }
        return []
    }

    private var hasUpcomingCommitment: Bool {
        schedule.contains { $0.status == .inProgress || (($0.status == .scheduled || $0.status == .confirmed) && ($0.endsAt ?? $0.startsAt.addingTimeInterval(3600)) > now) }
    }
    private var urgentCard: CardData? {
        GoaliathCardOwnerPolicy.filter(cardData, userId: live.profile?.userId ?? "").first { $0.cardDataType.post?.ownerUpdate == "expiring" || $0.cardDataType.post?.ownerUpdate == "new_response" }
    }
    private func selectDefaultCard() {
        guard !hasSelectedCard else { return }
        if let urgentCard { selectedCard = urgentCard; if let index = rotatingPool.firstIndex(where: { $0.cardDataId == urgentCard.cardDataId }) { cardGroupIndex = index / discoverySlotCount }; return }
        if let first = readinessCards.first { selectedCard = first; cardGroupIndex = 0 }
        else if selectedCard.cardDataId.isEmpty || selectedCard.cardDataTypeId == GoaliathReadinessPrompt.cardType { selectedCard = allowedCards.first ?? GoaliathLiveEmptyCard.placeholder }
    }
    private var allowedCards: [CardData] {
        readinessCards + goalResolutionCards + live.nudges.map(\.card) + GoaliathCardOwnerPolicy.filter(cardData, userId: live.profile?.userId ?? "")
    }

    private var rotatingPool: [CardData] {
        allowedCards.filter { card in
            if readinessPinned && card.cardDataId == GoaliathReadinessPrompt.cardID { return false }
            guard let pinnedActivity else { return true }
            return card.cardDataId != pinnedActivity.id && card.cardDataType.activity?.activityId != pinnedActivity.id
        }
    }

    private var discoverySlotCount: Int { 5 - (readinessPinned ? 1 : 0) - (pinnedActivity == nil ? 0 : 1) }
    private var groupCount: Int {
        max(1, (rotatingPool.count + discoverySlotCount - 1) / discoverySlotCount)
    }

    private var visibleCards: [CardData] {
        let pool = rotatingPool
        guard !pool.isEmpty else { return [] }
        let start = (cardGroupIndex % groupCount) * discoverySlotCount
        let count = min(discoverySlotCount, pool.count)
        return (0..<count).map { pool[(start + $0) % pool.count] }
    }

    /// Allows the pin to re-select when the hosting view receives a new server snapshot.
    private var scheduleSignature: String {
        schedule.map {
            "\($0.id)|\($0.status.rawValue)|\($0.startsAt.timeIntervalSince1970)|\($0.endsAt?.timeIntervalSince1970 ?? 0)|\($0.actualStartedAt?.timeIntervalSince1970 ?? 0)"
        }.joined(separator: ";")
    }

    private func reconcilePin(at time: Date) {
        let oldID = pinnedID
        let options = schedule.map {
            GoaliathPinCandidate(
                id: $0.id,
                startsAt: $0.startsAt,
                endsAt: $0.endsAt,
                actualStartedAt: $0.actualStartedAt,
                status: $0.status.rawValue
            )
        }
        pinnedID = GoaliathPinSelector.selectID(from: options, at: time, holding: oldID)
        if oldID != pinnedID {
            cardGroupIndex = 0
        }
    }

    private func reloadLocalSchedule() {
        guard scheduleActivities == nil else { return }
        do {
            localDrafts = try GoaliathTimelineStore.loadDrafts()
            scheduleError = nil
        } catch {
            scheduleError = "Couldn't load your schedule: \(error.localizedDescription)"
        }
        reconcilePin(at: Date())
    }

    private func changeCardGroup(_ direction: TileSlideDirection, preserveSelection: Bool = false) {
        guard !rotatingPool.isEmpty, groupCount > 1 else { return }
        let step = direction == .next ? 1 : -1
        let next = (cardGroupIndex + step + groupCount) % groupCount
        openedOwnerResponseID = nil
        withAnimation(.easeInOut(duration: 0.4)) {
            slideDirection = direction
            cardGroupIndex = next
            if !preserveSelection, let first = visibleCards.first { selectedCard = first }
        }
    }

    private func changeStatus(_ status: TimelineScheduleStatus, for item: GoaliathScheduleActivity) {
        if scheduleActivities != nil {
            // A backend-supplied schedule must stay authoritative.
            onSetScheduleStatus?(item, status)
            openedPinnedActivity = nil
            return
        }
        guard let id = item.localDraftID else { return }
        do {
            try GoaliathTimelineStore.updateScheduleStatus(id: id, to: status)
            reloadLocalSchedule()
            openedPinnedActivity = schedule.first(where: { $0.id == item.id })
            if status == .completed || status == .cancelled || status == .skipped {
                openedPinnedActivity = nil
            }
        } catch {
            scheduleError = "Couldn't update the activity: \(error.localizedDescription)"
        }
    }

    private func handleCardUpdateAction(_ action: GoaliathCardUpdateAction) async {
        do {
            switch action {
            case .thankGifter(let giftId,let message):
                try await live.thankGifter(giftId,text:message)
            case .reactToStatus(let memberId,let statusDate,let emoji):
                try await live.reactToStatus(memberId:memberId,statusDate:statusDate,emoji:emoji)
            case .commentOnStatus(let memberId,let statusDate,let text):
                try await live.commentOnStatus(memberId:memberId,statusDate:statusDate,text:text)
            case .addSuggestionToSchedule(let kind,let id,let at):
                try await live.addSuggestionToSchedule(kind,sourceId:id,at:at)
            case .ignoreSuggestion(let kind,let id):
                try await live.ignoreSuggestion(kind,sourceId:id)
            case .updateSuggestion(let kind, let id, let title, let description, let media):
                try await live.updateSuggestion(kind, id: id, title: title, description: description, media: media)
            case .respondToSuggestion(let id, let text):
                try await live.respondToSuggestion(contentId: id, text: text)
            case .editActivity(let id, let title, let details, let startsAt, let endsAt, let location):
                try await live.editActivity(id: id, title: title, details: details, startsAt: startsAt, endsAt: endsAt, location: location)
            case .editSharedActivity(let id, let title, let details, let startsAt, let endsAt, let location):
                try await live.editSharedActivity(id: id, title: title, details: details,
                    startsAt: startsAt, endsAt: endsAt, location: location)
            case .activity(let id,let operation):
                guard let item=live.schedule.first(where:{$0.id==id}) else {
                    throw GoaliathAPIError(status:404,message:"This activity is not on your schedule")
                }
                switch operation {
                case .open: break
                case .begin: try await live.setActivityStatus(item,to:.inProgress)
                case .confirm: try await live.setActivityStatus(item,to:.confirmed)
                case .skip: try await live.setActivityStatus(item,to:.skipped)
                case .complete: try await live.setActivityStatus(item,to:.completed)
                }
            }
        } catch { live.errorMessage=error.localizedDescription }
    }

    private func handleRequestAction(_ action: RequestPostAction) async {
        do {
            switch action {
            case .respond(let id,let text): try await live.postReply(text, postId: id)
            case .respondMedia(let id,let text,let media): try await live.postReply(text, postId: id, media: media)
            case .askForDetails(let id,let question): try await live.postReply(question, postId: id)
            case .skip(let id): try await live.dismissPost(id)
            case .report(let id,let reason,let notes): try await live.reportPost(id, reason: reason, notes: notes)
            case .edit(let id,let subject,let body,let expiry): try await live.editPost(id: id, subject: subject, body: body, expiresAt: expiry)
            case .end(let id): try await live.endPost(id: id)
            }
        } catch { live.errorMessage = error.localizedDescription }
    }
    private func handleTipAction(_ action: TipPostAction) async {
        do {
            switch action {
            case .respond(let id,let text): try await live.postReply(text, postId: id)
            case .ignore(let id): try await live.dismissPost(id)
            case .report(let id,let reason,let notes): try await live.reportPost(id, reason: reason, notes: notes)
            case .addToSchedule(let id,let at,let target): try await live.scheduleTip(id, title: target.title, at: at)
            case .edit(let id,let subject,let body,let expiry): try await live.editPost(id: id, subject: subject, body: body, expiresAt: expiry)
            case .end(let id): try await live.endPost(id: id)
            }
        } catch { live.errorMessage = error.localizedDescription }
    }
    private func handleCommentAction(_ action: CommentPostAction) async {
        do {
            switch action {
            case .respond(let id,let text): try await live.postReply(text, postId: id)
            case .save(let id): try await live.savePost(id)
            case .skip(let id): try await live.dismissPost(id)
            case .report(let id,let reason,let notes): try await live.reportPost(id, reason: reason, notes: notes)
            }
        } catch { live.errorMessage = error.localizedDescription }
    }

    private func markOpenedResponseIfNeeded(_ card: CardData) {
        // Keep the acknowledged update on-screen until the owner chooses
        // another card, so its title, media and replies remain readable.
        if openedOwnerResponseID != card.cardDataId { openedOwnerResponseID = nil }
        guard !live.isPreviewMode,
              let post = card.cardDataType.post,
              post.ownerUpdate == "new_response",
              post.posterId == live.profile?.userId,
              !markedOwnerPostIDs.contains(post.postId) else { return }
        markedOwnerPostIDs.insert(post.postId)
        openedOwnerResponseID = post.postId
        _Concurrency.Task { @MainActor in
            // In-flight deduplication only. Another reply may arrive for the
            // same post later in this session and must be markable too.
            defer { markedOwnerPostIDs.remove(post.postId) }
            do { try await live.markOwnerPostUpdateRead(id: post.postId) }
            catch { live.errorMessage = error.localizedDescription }
        }
    }

    // Keep each view and modifier group independently type-checked.
    var body: some View {
        presentedHome
    }

    private var cardContent: some View {
        CardContentLayer(geometry: geometry, selectedCard: $selectedCard,
            currentUserId: live.profile?.userId ?? "",
            onCardUpdateAction: { action in
                _Concurrency.Task { await handleCardUpdateAction(action) }
            },
                         onMessageAction: { action in
                             _Concurrency.Task { @MainActor in
                                 do { try await live.handleConversationAction(action) }
                                 catch { live.errorMessage = error.localizedDescription }
                             }
                         },
            onLoadPostReplies: { try await live.replies(postId: $0) },
            onReplyToPost: { postId, parentReplyId, text in
                try await live.postReply(text, postId: postId, parentReplyId: parentReplyId)
            },
            onLoadSuggestionResponses: { try await live.suggestionResponses(contentId: $0) },
            onLoadMessages: { try await live.conversationEntries($0) },
          
            onRequestPostAction: { action in
                _Concurrency.Task { await handleRequestAction(action) }
            },
            onTipPostAction: { action in
                _Concurrency.Task { await handleTipAction(action) }
            },
            onCommentPostAction: { action in
                _Concurrency.Task { await handleCommentAction(action) }
            },
            onSubmitForm: { response in try await live.submitQuestionnaire(response) },
            onFinishGoalResolution: { finishGoalResolutionCard() },
            onOpenSchedule: { showSchedule = true })
    }

    private var homeOverlay: some View {
        HomeOverLay(
            geometry: geometry,
            showMenu: $showMenu,
            showGoals: $showGoals,
            cardData: visibleCards,
            selectedCard: $selectedCard,
            currentPage: (cardGroupIndex % groupCount) + 1,
            pageCount: groupCount,
            slideDirection: slideDirection,
            onPrevious: { changeCardGroup(.previous) },
            onNext: { changeCardGroup(.next) },
            pinnedActivity: pinnedActivity,
            readinessCard: readinessCards.first,
            showSchedule: $showSchedule,
            now: now,
            onPinnedTap: { openedPinnedActivity = $0 },
            onDiscoverySelect: { card in
                // Only an explicit user tap acknowledges an unread response.
                // Automatic initial selection or feed refresh must not consume it.
                hasSelectedCard = true
                markOpenedResponseIfNeeded(card)
            }
        )
    }

    private var homeLayout: some View {
        ZStack(alignment: .leading) {
            ZStack {
                background.ignoresSafeArea()
                cardContent
                homeOverlay
            }
            .disabled(showMenu)
            .blur(radius: showMenu ? 2 : 0)
            .fullScreenCover(isPresented: $showGoals) {
                PickGoalsView(geometry: geometry, showGoals: $showGoals)
            }

            if showMenu {
                Color.black.opacity(0.3).ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                            showMenu = false
                        }
                    }
                SideMenuView(
                    primary: primary,
                    secondary: secondary,
                    accent: accent,
                    onSelect: { destination in
                        showMenu = false
                        activeMenuDestination = destination
                    },
                    onSignOut: onSignOut == nil ? nil : {
                        showSignOutConfirmation = true
                    },
                    onOpenGoals: {
                        showMenu = false
                        showGoals = true
                    }
                )
                .frame(width: geometry.size.width * 0.72)
                .transition(.move(edge: .leading))
                .zIndex(1)
            }
        }
    }

    private var initialHome: some View {
        homeLayout
        .onAppear {
            if live.isPreviewMode {
                demoChats.configurePreview()
            } else {
                demoChats.configure(api: live.api, currentUserId: live.profile?.userId ?? "")
                demoChats.applySnapshot(live.conversations)
            }
            now = Date()
            reloadLocalSchedule()
            reconcilePin(at: now)
            selectDefaultCard()
        }
        .task(id: "\(live.profile?.userId ?? "")|\(live.isPreviewMode)|\(scenePhase == .active)") {
            if live.profile != nil, !live.isPreviewMode, scenePhase == .active {
                await live.refreshReadiness()
            }
        }
    }

    private var readinessObservedHome: some View {
        initialHome
        .onChange(of: live.readiness?.card) { previous, prompt in
            if previous?.id != prompt?.id { cardGroupIndex = 0 }
            if let prompt {
                if !hasSelectedCard { selectDefaultCard() }
                else if selectedCard.cardDataTypeId == GoaliathReadinessPrompt.cardType {
                    selectedCard = prompt.card
                } else if let index = rotatingPool.firstIndex(where: { $0.cardDataId == selectedCard.cardDataId }) {
                    cardGroupIndex = index / discoverySlotCount
                }
            } else if selectedCard.cardDataTypeId == GoaliathReadinessPrompt.cardType {
                selectedCard = readinessCards.first ?? rotatingPool.first ?? GoaliathLiveEmptyCard.placeholder
            } else if let index = rotatingPool.firstIndex(where: { $0.cardDataId == selectedCard.cardDataId }) {
                cardGroupIndex = index / discoverySlotCount
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { _ in
            if scenePhase == .active { _Concurrency.Task { await live.refreshReadiness() } }
        }
        .onChange(of: readinessPinned) { _, pinned in
            if !hasSelectedCard { selectDefaultCard() }
            else if !pinned && selectedCard.cardDataTypeId == GoaliathReadinessPrompt.cardType {
                selectedCard = rotatingPool.first ?? GoaliathLiveEmptyCard.placeholder
            }
        }
        .onChange(of: urgentCard?.cardDataId) { _, _ in selectDefaultCard() }
        .onChange(of: showSchedule) { _, shown in
            if !shown { _Concurrency.Task { await live.refreshReadiness() } }
        }
    }

    private var scheduleObservedHome: some View {
        readinessObservedHome
        .onReceive(live.$conversations) { items in
            if !live.isPreviewMode { demoChats.applySnapshot(items) }
        }
        .onChange(of: scheduleSignature) { _ in
            reconcilePin(at: Date())
            if scenePhase == .active { _Concurrency.Task { await live.refreshReadiness() } }
        }
        .onChange(of: goalResolutionIsDue) { due in
            // On insertion/removal, keep the selected tile visible if possible.
            if !due && selectedCard.cardDataTypeId == GoaliathGoalResolutionCard.type {
                selectedCard = allowedCards.first ?? GoaliathLiveEmptyCard.placeholder
                cardGroupIndex = 0
            } else if let index = rotatingPool.firstIndex(where: { $0.cardDataId == selectedCard.cardDataId }) {
                cardGroupIndex = index / discoverySlotCount
            }
        }
    }

    private var feedObservedHome: some View {
        scheduleObservedHome
        .onReceive(live.$nudges) { fresh in
            if !hasSelectedCard, let urgentCard { selectedCard = urgentCard; return }
            if selectedCard.cardDataTypeId == GoaliathReadinessPrompt.cardType, readinessPinned { return }
            if selectedCard.cardDataTypeId == GoaliathGoalResolutionCard.type, !goalResolutionCards.isEmpty { return }
            if !hasSelectedCard, let first = ((readinessPinned ? readinessCards : []) + goalResolutionCards + fresh.map(\.card)).first {
                selectedCard = first
                cardGroupIndex = 0
            } else if let same = fresh.first(where: { "nudge:\($0.id)" == selectedCard.cardDataId }) {
                selectedCard = same.card
            } else if selectedCard.cardDataTypeId == "nudge" {
                selectedCard = fresh.first?.card ?? allowedCards.first ?? GoaliathLiveEmptyCard.placeholder
                cardGroupIndex = 0
            }
        }
        .onReceive(live.$cards) { refreshed in
            // A feed refresh can change a card's ownerUpdate, title or actions
            // WITHOUT changing its ID. Do not retain a stale @State copy.
            guard let viewer = live.profile?.userId, !viewer.isEmpty else {
                selectedCard = GoaliathLiveEmptyCard.placeholder
                cardGroupIndex = 0
                return
            }
            let eligible = readinessCards + goalResolutionCards + live.nudges.map(\.card) + GoaliathCardOwnerPolicy.filter(refreshed, userId: viewer)
            if !hasSelectedCard, let urgent = eligible.first(where: { $0.cardDataType.post?.ownerUpdate == "expiring" || $0.cardDataType.post?.ownerUpdate == "new_response" }) {
                selectedCard = urgent
                if let index = rotatingPool.firstIndex(where: { $0.cardDataId == urgent.cardDataId }) { cardGroupIndex = index / discoverySlotCount }
                return
            }
            if !hasSelectedCard, let first = readinessCards.first { selectedCard = first; cardGroupIndex = 0; return }
            if let newer = eligible.first(where: { $0.cardDataId == selectedCard.cardDataId }) {
                selectedCard = newer
            } else if openedOwnerResponseID == selectedCard.cardDataId,
                      selectedCard.cardDataType.post?.posterId == viewer,
                      selectedCard.cardDataType.post?.ownerUpdate == "new_response" {
                // The backend correctly drops an acknowledged notification from
                // the feed. Don't make it disappear while the owner is reading it.
            } else {
                openedOwnerResponseID = nil
                selectedCard = eligible.first ?? GoaliathLiveEmptyCard.placeholder
                cardGroupIndex = 0
            }
        }
    }

    private var timedHome: some View {
        feedObservedHome
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                now = Date()
                reloadLocalSchedule()
                reconcilePin(at: now)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathTimelineDidChange)
            .receive(on: RunLoop.main)) { _ in
                reloadLocalSchedule()
            }
        .onReceive(cardRotationTimer) { _ in
            let latest = Date()
            now = latest
            reconcilePin(at: latest)
            if scenePhase == .active { _Concurrency.Task { await live.refreshReadiness() } }
            guard !showMenu, !showGoals, activeMenuDestination == nil,
                  openedPinnedActivity == nil, !showSchedule, scenePhase == .active else { return }
            if !hasSelectedCard, let urgentCard, selectedCard.cardDataId == urgentCard.cardDataId { return }
            if selectedCard.cardDataTypeId == GoaliathReadinessPrompt.cardType && readinessPinned {
                changeCardGroup(.next, preserveSelection: true)
                return
            }
            if selectedCard.cardDataTypeId == GoaliathGoalResolutionCard.type {
                if goalResolutionCards.isEmpty {
                    selectedCard = allowedCards.first ?? GoaliathLiveEmptyCard.placeholder
                    cardGroupIndex = 0
                }
                return
            }
            if selectedCard.cardDataId.isEmpty, let first = allowedCards.first {
                cardGroupIndex = 0; selectedCard = first
            } else { changeCardGroup(.next) }
        }
    }

    private var dialogHome: some View {
        timedHome
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: showMenu)
        .confirmationDialog("Sign out of Goaliath?", isPresented: $showSignOutConfirmation, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                showMenu = false
                onSignOut?()
            }
        } message: {
            Text("You'll return to the welcome screen.")
        }
    }

    private var errorObservedHome: some View {
        dialogHome
        .alert("Goaliath", isPresented: liveErrorPresented) {
            Button("OK", role: .cancel) { live.errorMessage = nil }
        } message: {
            Text(live.errorMessage ?? "Something went wrong")
        }
    }

    private var activitySheetHome: some View {
        errorObservedHome
        .sheet(item: $openedPinnedActivity) { captured in
            pinnedActivitySheet(captured)
        }
        .alert("Schedule update", isPresented: scheduleErrorPresented) {
            Button("OK", role: .cancel) { scheduleError = nil }
        } message: {
            Text(scheduleError ?? "Please try again.")
        }
    }

    private var presentedHome: some View {
        activitySheetHome
        .fullScreenCover(item: $activeMenuDestination) { destination in
            menuDestinationView(destination)
        }
    }

    private var liveErrorPresented: Binding<Bool> {
        Binding(
            get: { live.errorMessage != nil },
            set: { presented in
                if !presented { live.errorMessage = nil }
            }
        )
    }

    private var scheduleErrorPresented: Binding<Bool> {
        Binding(
            get: { scheduleError != nil },
            set: { presented in
                if !presented { scheduleError = nil }
            }
        )
    }

    private typealias PinnedActivityEdit = (String, String, Date, Date?, String) -> Void

    private func pinnedActivitySheet(_ captured: GoaliathScheduleActivity) -> some View {
        let current = schedule.first(where: { $0.id == captured.id }) ?? captured
        let canUpdate = current.localDraftID != nil || onSetScheduleStatus != nil
        let edit = pinnedActivityEditor(for: current)
        return GoaliathPinnedActivityDetailView(
            activity: current,
            onChangeStatus: { status in changeStatus(status, for: current) },
            onOpenActivity: onOpenScheduleActivity,
            canUpdateStatus: canUpdate,
            onEditActivity: edit
        )
    }

    private func pinnedActivityEditor(for current: GoaliathScheduleActivity) -> PinnedActivityEdit? {
        switch current.status {
        case .completed, .skipped, .cancelled:
            return nil
        default:
            return { title, details, startsAt, endsAt, location in
                editPinnedActivity(current, title: title, details: details,
                                   startsAt: startsAt, endsAt: endsAt, location: location)
            }
        }
    }

    private func editPinnedActivity(_ current: GoaliathScheduleActivity,
                                    title: String, details: String,
                                    startsAt: Date, endsAt: Date?, location: String) {
        if let localID = current.localDraftID {
            do {
                try GoaliathTimelineStore.updateScheduleDetails(
                    id: localID, title: title, details: details,
                    startsAt: startsAt, endsAt: endsAt, location: location)
                reloadLocalSchedule()
            } catch { scheduleError = error.localizedDescription }
        } else {
            _Concurrency.Task { @MainActor in
                do {
                    try await live.editActivity(id: current.id, title: title, details: details,
                                                startsAt: startsAt, endsAt: endsAt, location: location)
                    openedPinnedActivity = live.schedule.first(where: { $0.id == current.id })
                } catch { live.errorMessage = error.localizedDescription }
            }
        }
    }

    private func menuDestinationView(_ destination: GoaliathMenuDestination) -> some View {
        NavigationStack {
            Group {
                switch destination {
                case .profile:
                    if let profile = live.profile { UserProfileView(profile: profile) }
                    else { ProgressView() }
                case .network: GoaliathMyNetworkView()
                case .chats: ChatView(store: demoChats)
                case .contributions: MyContributionsView(contributions: live.contributions)
                case .support: ContactSupportView(store: demoChats)
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { activeMenuDestination = nil }
                        .foregroundStyle(accent)
                }
            }
        }
    }
}

enum TileSlideDirection {
    case next
    case previous
}
