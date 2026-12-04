import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import AVFoundation
import UIKit

// All category choices and their fields stay on screen two. Spotter is a
// subordinate catalog sheet rather than a third creation step.
private enum ComposerActivityType: String, CaseIterable, Identifiable {
    case meal, workout, task, other
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .meal: return "fork.knife"
        case .workout: return "figure.run"
        case .task: return "checklist"
        case .other: return "sparkles"
        }
    }
}
private enum ComposerActivitySource: String, CaseIterable { case browse, custom }
private enum ComposerTokenMode: String, CaseIterable { case send, buy }

struct GoaliathTimelineDetailsView: View {
    let option: GoaliathTimelineOption
    @Binding var busy: Bool
    let onDone: () -> Void

    init(option: GoaliathTimelineOption, busy: Binding<Bool>, onDone: @escaping () -> Void, initialTitle: String = "", initialActivityDate: Date? = nil) {
        self.option = option
        self._busy = busy
        self.onDone = onDone
        self._title = State(initialValue: initialTitle)
        self.privateScheduleEntry = option == .activity && initialActivityDate != nil
        if let day = initialActivityDate, option == .activity {
            let calendar = Calendar.current
            let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
            let start = max(morning, Date().addingTimeInterval(30 * 60))
            _startsAt = State(initialValue: start)
            _endsAt = State(initialValue: start.addingTimeInterval(30 * 60))
            _scope = State(initialValue: .privateOnly)
        }
        if !initialTitle.isEmpty && option == .request {
            self._hasExpiry = State(initialValue: true)
            self._expiry = State(initialValue: Date().addingTimeInterval(86400))
        }
    }
    private let privateScheduleEntry: Bool
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var title = ""
    @State private var details = ""
    @State private var scope: TimelineVisibilityScope = .everyone
    @State private var reviewAudience = false
    @State private var audienceConfirmed = false
    @State private var area = ""
    @State private var goalId = ""
    @State private var hasExpiry = false
    @State private var expiry = Date().addingTimeInterval(7 * 86400)
    @State private var type: ComposerActivityType = .meal
    @State private var duration = 30
    @State private var steps = ""
    @State private var source: ComposerActivitySource = .custom
    @State private var catalogSearch = ""
    @State private var catalog: [GoaliathActivityCatalogItem] = []
    @State private var chosenCatalog: GoaliathActivityCatalogItem?
    @State private var loadingCatalog = false
    @State private var catalogError: String?
    @State private var catalogRetry = 0
    @State private var startsAt = Date().addingTimeInterval(30 * 60)
    @State private var endsAt = Date().addingTimeInterval(60 * 60)
    @State private var hasEnd = true
    @State private var location = ""
    @State private var spotter: SpotterOffering?
    @State private var showSpotter = false
    @State private var tokenMode: ComposerTokenMode = .send
    @State private var recipients: [GoaliathGiftRecipient] = []
    @State private var recipient: GoaliathGiftRecipient?
    @State private var recipientSearch = ""
    @State private var recipientError: String?
    @State private var loadingRecipients = false
    @State private var recipientRetry = 0
    @State private var amount = "10"
    @State private var message = ""
    @State private var confirmGift = false
    @State private var giftAttempt: GoaliathComposerGiftInput?
    @State private var giftKey = UUID().uuidString
    @State private var bookingKey = UUID().uuidString
    @StateObject private var attachments = GoaliathComposerMediaStore()
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showMediaFiles = false
    @State private var showMediaPhotos = false
    @State private var cameraMode: GoaliathComposerCameraMode?
    @State private var cameraSettingsAvailable = false
    @State private var mediaStatus: String?
    @State private var mediaError: String?
    @State private var draftViewer: String?
    @State private var problem: String?
    @State private var success: String?
    @State private var uncertainSave = false
    @State private var showLeaveGift = false

    private let accent = Color(hex: "526FA5")
    private let ink = Color(hex: "263B55")
    private let muted = Color(hex: "637D91")
    private var cleanTitle: String { clean(title) }
    private var cleanDetails: String { clean(details) }
    private var balance: Int { live.profile?.tokens.balance ?? 0 }
    private var fixedSpotterTime: Bool { spotter?.isScheduledClass == true }
    private var parsedSteps: [String] { lines(steps) }
    // Staging files on-device is separate from sending them to public storage.
    // The audience is checked only at submission; selecting media never changes it.
    private var supportsOwnMedia: Bool { chosenCatalog == nil && spotter == nil }
    private var allowsUploads: Bool {
        GoaliathComposerMediaPolicy.canUpload(supportsOwnMedia: supportsOwnMedia)
    }
    private var canStageMedia: Bool {
        GoaliathComposerMediaPolicy.canStage(supportsOwnMedia: supportsOwnMedia, uncertainSave: uncertainSave,
            draftViewer: draftViewer, currentViewer: live.profile?.userId)
    }
    private var canPickMedia: Bool {
        GoaliathComposerMediaPolicy.canPick(canStage: canStageMedia, busy: busy, remaining: attachments.remaining)
    }
    private var isSocialContent: Bool { option == .request || option == .tip || option == .suggestion }
    private var needsAudienceReview: Bool { isSocialContent || (option == .activity && supportsOwnMedia) }
    private var allowedAudiences: [TimelineVisibilityScope] {
        TimelineVisibilityScope.creationOptions(allowsPrivate: !isSocialContent)
    }
    private var audienceArea: String? { scope.requiresArea ? clean(area) : nil }
    private var giftInput: GoaliathComposerGiftInput? {
        guard let recipient, let count = Int(amount), (1...500).contains(count), count <= balance, message.utf16.count <= 500 else { return nil }
        return .init(receiverId: recipient.id, tokenCount: count, message: clean(message))
    }
    private var mediaValid: Bool { !attachments.hasFiles || allowsUploads }
    private var canSubmit: Bool {
        guard !busy, !uncertainSave, success == nil, !live.isPreviewMode, let viewer = live.profile?.userId, draftViewer == nil || draftViewer == viewer, mediaValid else { return false }
        if option == .tokens { return tokenMode == .send && (giftAttempt != nil || giftInput != nil) }
        if option == .activity, let offer = spotter {
            return startsAt > Date().addingTimeInterval(-60) && (!hasEnd || endsAt > startsAt) && (!offer.isScheduledClass || (offer.startsAt != nil && offer.endsAt != nil))
        }
        guard !needsAudienceReview || allowedAudiences.contains(scope) else { return false }
        let bounds = option == .suggestion ? 3...160 : (option == .activity ? 2...240 : 3...240)
        guard bounds.contains(cleanTitle.utf16.count), cleanDetails.utf16.count <= 4000,
              !scope.requiresArea || (1...160).contains(clean(area).utf16.count), mediaValid else { return false }
        switch option {
        case .request, .tip: return cleanDetails.utf16.count >= 3 && (!hasExpiry || expiry > Date())
        case .suggestion:
            let stepLength = parsedSteps.enumerated().reduce(2) { $0 + $1.element.utf16.count + String($1.offset + 1).count + 3 }
            return cleanDetails.utf16.count >= 3 && parsedSteps.count <= 30 && parsedSteps.allSatisfy { $0.utf16.count <= 240 }
                && (type == .meal || cleanDetails.utf16.count + stepLength <= 4000)
        case .activity: return startsAt > Date().addingTimeInterval(-60) && (!hasEnd || endsAt > startsAt) && location.utf16.count <= 160 && (source == .custom || chosenCatalog != nil)
        default: return false
        }
    }

    private var composerForm: some View {
        Form {
            if let success {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                        Text(success).font(.title2.bold()).foregroundStyle(ink)
                        Button("Done", action: onDone).buttonStyle(.borderedProminent)
                    }.padding(.vertical, 8)
                }
            } else {
                introSection
                switch option {
                case .request, .tip: postSections
                case .suggestion: suggestionSections
                case .activity: activitySections
                case .tokens: tokenSections
                case .goal: EmptyView() // handled directly in AddToTimelineSheet
                }
                if option != .tokens { mediaSection }
                if let problem { Section { Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.red).font(.footnote) } }
                if live.isPreviewMode { Section { Text("Preview only. Sign in to save changes.").font(.footnote) } }
                if option != .tokens || tokenMode == .send { submitSection }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color(hex: "EDF6F9").ignoresSafeArea())
        .navigationTitle(option.title).navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy || giftAttempt != nil)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(success == nil ? "Cancel" : "Done") { if giftAttempt != nil { showLeaveGift = true } else { onDone() } }.disabled(busy) } }
        .interactiveDismissDisabled(busy || giftAttempt != nil)
        .sheet(isPresented: $showSpotter) {
            GoaliathSpotterCatalogView { offer in selectSpotter(offer) }
        }
        .confirmationDialog("Send tokens?", isPresented: $confirmGift, titleVisibility: .visible) {
            Button("Send \(giftInput?.tokenCount ?? 0) tokens") { _Concurrency.Task { await submit() } }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Send \(giftInput?.tokenCount ?? 0) tokens to \(recipient?.name ?? "this member")? This transfers tokens from your wallet.")
        }
        .confirmationDialog("Leave this transfer?", isPresented: $showLeaveGift, titleVisibility: .visible) {
            Button("Leave and check wallet", role: .destructive) { onDone() }
            Button("Stay", role: .cancel) { }
        } message: {
            Text("We could not confirm the last transfer. Check your wallet before sending again. Staying here lets you safely retry the same transfer.")
        }
    }

    var body: some View {
        composerForm
        .sheet(isPresented: $reviewAudience, onDismiss: {
            if audienceConfirmed {
                audienceConfirmed = false
                _Concurrency.Task { await submit() }
            }
        }) {
            GoaliathAudienceReview(scope: $scope, area: $area, choices: allowedAudiences,
                hasAttachments: attachments.hasFiles, previouslyPublicAttachments: attachments.items.contains { $0.uploadedPrivately == false }, extraNotice: option == .activity ? "Shared activities include their title, notes, scheduled time and location. Only share details you are comfortable disclosing." : nil,
                onConfirm: { audienceConfirmed = true; reviewAudience = false },
                onCancel: { audienceConfirmed = false; reviewAudience = false })
        }
        .fullScreenCover(item: $cameraMode) { mode in
            GoaliathComposerCamera(mode: mode, onCapture: handleCameraCapture, onCancel: { cameraMode = nil })
                .ignoresSafeArea()
        }
        .photosPicker(isPresented: $showMediaPhotos, selection: $photoItems,
                      maxSelectionCount: max(1, attachments.remaining), selectionBehavior: .ordered,
                      matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onAppear { if draftViewer == nil { draftViewer = live.profile?.userId } }
        .onChange(of: live.profile?.userId) { _, viewer in
            if draftViewer == nil {
                // Never carry a preview or signed-out draft's files into a new account.
                if viewer != nil { attachments.removeAll(); cameraMode = nil; showMediaPhotos = false; showMediaFiles = false }
                draftViewer = viewer
            } else if let original = draftViewer, viewer != original {
                attachments.removeAll()
                cameraMode = nil
                showMediaPhotos = false
                showMediaFiles = false
                uncertainSave = true
                problem = "Your account changed. Close this form and start again."
            }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            guard canPickMedia else { photoItems = []; mediaError = "The form changed or the attachment limit was reached. Please try again."; return }
            let viewer = draftViewer
            busy = true
            _Concurrency.Task { await importPhotos(items, viewer: viewer) }
        }
        .fileImporter(isPresented: $showMediaFiles, allowedContentTypes: [.jpeg, .png, .heic, UTType(filenameExtension: "webp") ?? .png, .movie, .mpeg4Movie, .quickTimeMovie, UTType(filenameExtension: "webm") ?? .movie], allowsMultipleSelection: true) { result in
            guard canPickMedia else { return }
            switch result {
            case .success(let urls):
                let viewer = draftViewer
                busy = true
                _Concurrency.Task { await importFiles(urls, viewer: viewer) }
            case .failure(let error): mediaError = error.localizedDescription
            }
        }
        .onChange(of: startsAt) { _, date in if !fixedSpotterTime && endsAt <= date { endsAt = date.addingTimeInterval(30 * 60) } }
        .onChange(of: type) { _, _ in if option == .activity { resetActivityType() } }
        .onChange(of: source) { _, _ in
            if option == .activity {
                if chosenCatalog != nil { title = ""; details = ""; scope = privateScheduleEntry ? .privateOnly : .everyone }
                chosenCatalog = nil; if spotter != nil { clearSpotter() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { notification in
            let domains = notification.userInfo?["domains"] as? Set<String> ?? []
            if !domains.isDisjoint(with: ["app", "discovery", "posts"]) { catalogRetry &+= 1; recipientRetry &+= 1 }
        }
    }

    private var introSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Label(option.title, systemImage: option.icon).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(ink)
                Text(option.subtitle).font(.subheadline).foregroundStyle(muted)
            }.padding(.vertical, 6)
        }
    }
    @ViewBuilder private var postSections: some View {
        Section(option == .request ? "What do you need?" : "What would you like to share?") {
            TextField(option == .request ? "e.g. Looking for a finance job" : "e.g. A better way to save money", text: $title, axis: .vertical).lineLimit(1...2)
            TextField(option == .request ? "Explain what help would make a difference" : "Explain your tip and why it helps", text: $details, axis: .vertical).lineLimit(4...8)
            if option == .request, let goals = live.profile?.activeGoals, !goals.isEmpty {
                Picker("Link to a goal", selection: $goalId) {
                    Text("None").tag("")
                    ForEach(goals) { goal in Text(goal.title).tag(goal.id) }
                }
            }
        }.disabled(busy)
        Section("Availability") {
            Toggle("Set an expiration", isOn: $hasExpiry)
            if hasExpiry { DatePicker("Expires", selection: $expiry, in: Date()...) }
        }.disabled(busy)
        audienceSection
    }
    @ViewBuilder private var suggestionSections: some View {
        Section("Suggestion type") { categoryPicker(includeOther: true) }.disabled(busy)
        Section("Your suggestion") {
            TextField("Give it a title", text: $title, axis: .vertical).lineLimit(1...2)
            TextField("What do you recommend and why?", text: $details, axis: .vertical).lineLimit(4...8)
            Stepper("Estimated time: \(duration) min", value: $duration, in: 1...240)
            TextField(type == .meal ? "Ingredients (one per line, optional)" : type == .workout ? "Exercises (one per line, optional)" : "Steps (one per line, optional)", text: $steps, axis: .vertical).lineLimit(3...6)
            if type == .other { Text("General suggestions are shown in the existing actionable suggestion card, with a General Suggestion title.").font(.caption).foregroundStyle(muted) }
        }.disabled(busy)
        audienceSection
    }
    @ViewBuilder private var activitySections: some View {
        Section("Activity type") {
            categoryPicker(includeOther: false)
            Picker("Source", selection: $source) {
                Text("Add my own").tag(ComposerActivitySource.custom)
                Text("Browse").tag(ComposerActivitySource.browse)
            }.pickerStyle(.segmented)
            if type == .workout {
                Button { showSpotter = true } label: { Label("Browse Goaliath Spotter", systemImage: "play.rectangle.fill") }
                if let spotter {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(spotter.title).font(.headline)
                        Text("\(spotter.kind.title) · \(spotter.priceLabel)").font(.caption).foregroundStyle(muted)
                        if spotter.priceCents > 0 { Text("Requires verified access before booking.").font(.caption).foregroundStyle(.orange) }
                        if spotter.kind == .partners { Text("Partner registration is confirmed by the venue.").font(.caption).foregroundStyle(muted) }
                        Button("Remove Spotter selection", role: .destructive) { clearSpotter() }.font(.footnote)
                    }
                }
            }
        }.disabled(busy || uncertainSave)
        if source == .browse && spotter == nil { catalogSection }
        if spotter == nil {
            Section("Activity details") {
                TextField("\(type.title) name", text: $title, axis: .vertical).lineLimit(1...2)
                TextField("Notes, instructions or what to prepare", text: $details, axis: .vertical).lineLimit(3...6)
            }.disabled(busy)
        }
        Section("When and where") {
            DatePicker("Start", selection: $startsAt).disabled(fixedSpotterTime)
            Toggle("Set end time", isOn: $hasEnd).disabled(fixedSpotterTime)
            if hasEnd { DatePicker("End", selection: $endsAt, in: startsAt...).disabled(fixedSpotterTime) }
            if spotter == nil { TextField("Location (optional)", text: $location) }
            else { Label(spotter?.kind == .partners ? (spotter?.location ?? "Partner venue") : "Goaliath Spotter", systemImage: "mappin") }
            if fixedSpotterTime { Text("This class has a fixed start and end time.").font(.caption).foregroundStyle(muted) }
        }.disabled(busy || uncertainSave)
        if spotter != nil { Section { Label("Spotter bookings are private.", systemImage: "lock.fill").font(.footnote).foregroundStyle(muted) } }
        else if chosenCatalog != nil { Section { Label("Activities copied from suggestions are private to protect the original author's audience.", systemImage: "lock.fill").font(.footnote).foregroundStyle(muted) } }
        else { audienceSection }
    }
    private func categoryPicker(includeOther: Bool) -> some View {
        Picker("Type", selection: $type) {
            ForEach(ComposerActivityType.allCases.filter { includeOther || $0 != .other }) { item in
                Text(item.title).tag(item)
            }
        }.pickerStyle(.segmented)
    }
    private var catalogSection: some View {
        Section("Browse \(type.title.lowercased()) suggestions") {
            TextField("Search available suggestions", text: $catalogSearch)
            if let chosenCatalog {
                Label("Selected: \(chosenCatalog.title)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                Text("The name and notes below are editable in your own activity.").font(.caption).foregroundStyle(muted)
            }
            if loadingCatalog { ProgressView("Loading suggestions…") }
            else if let catalogError { Text(catalogError).font(.footnote).foregroundStyle(.red); Button("Try again") { catalogRetry &+= 1 } }
            else if catalog.isEmpty { Text("No matching suggestions. Switch to Add my own to create an activity.").font(.footnote).foregroundStyle(muted) }
            else {
                ForEach(catalog) { item in
                    Button {
                        chosenCatalog = item; title = item.title; details = item.description; scope = .privateOnly; problem = nil
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.headline).foregroundStyle(ink)
                                if !item.description.isEmpty { Text(item.description).font(.caption).foregroundStyle(muted).lineLimit(2) }
                            }
                            Spacer(); Image(systemName: chosenCatalog?.id == item.id ? "checkmark.circle.fill" : "plus.circle").foregroundStyle(accent)
                        }
                    }.buttonStyle(.plain)
                }
            }
        }
        .disabled(busy)
        .task(id: "\(live.profile?.userId ?? "")|\(type.rawValue)|\(catalogSearch)|\(catalogRetry)") { await loadCatalog() }
    }
    private var audienceSection: some View {
        Section("Who can see this?") {
            Picker("Audience", selection: $scope) {
                ForEach(allowedAudiences) { item in Label(item.title, systemImage: item.icon).tag(item) }
            }
            if scope.requiresArea { TextField(scope == .city ? "Your profile city" : "Your profile area", text: $area) }
            Text(scope.audienceDescription(area: audienceArea)).font(.caption).foregroundStyle(muted)
        }.disabled(busy)
    }
    private var mediaSection: some View {
        Section {
            if spotter != nil {
                Text("Spotter sessions use the trainer's media. Your own attachments are available for custom activities.")
                    .font(.caption).foregroundStyle(muted)
            } else if chosenCatalog != nil {
                Text("Activities copied from suggestions retain the source media. To add your own attachments, create a custom activity.")
                    .font(.caption).foregroundStyle(muted)
            } else {
                mediaSourceButton("Choose photos or videos", icon: "photo.on.rectangle.angled") {
                    mediaError = nil; showMediaPhotos = true
                }
                mediaSourceButton("Browse photo or video files", icon: "folder.badge.plus") {
                    mediaError = nil; showMediaFiles = true
                }
                mediaSourceButton("Take photo", icon: "camera") {
                    _Concurrency.Task { await prepareCamera(.photo) }
                }
                mediaSourceButton("Record video", icon: "video") {
                    _Concurrency.Task { await prepareCamera(.video) }
                }
                if cameraSettingsAvailable {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: { Label("Open Settings to allow camera or microphone", systemImage: "gear") }
                    .buttonStyle(.borderless)
                }
                if attachments.remaining == 0 {
                    Text("Attachment limit reached. Remove a file to add another.")
                        .font(.caption).foregroundStyle(muted)
                }
                if live.isPreviewMode || live.profile == nil {
                    Text("You can preview local attachments. Sign in to save and upload them.")
                        .font(.caption).foregroundStyle(muted)
                }
                if scope == .privateOnly {
                    Label("Attachments will be uploaded to private storage when you save.", systemImage: "lock.shield")
                        .font(.caption).foregroundStyle(muted)
                } else {
                    Label("Uploaded files are public, including outside Goaliath. Only attach media you want to share publicly.", systemImage: "globe")
                        .font(.caption).foregroundStyle(muted)
                }
            }
            ForEach(attachments.items) { item in
                GoaliathComposerAttachmentRow(item: item, remove: { attachments.remove(item.id); mediaError = nil })
            }
            if attachments.hasFiles && !allowsUploads {
                Text("Remove the attachments before saving this booking or copied activity, or return to a custom activity.")
                    .font(.footnote).foregroundStyle(.orange)
            }
            if let mediaStatus { ProgressView(mediaStatus).font(.footnote) }
            if let mediaError { Label(mediaError, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Photos & videos")
        } footer: {
            Text("\(attachments.items.count)/12 files • up to 8 per type • 16 MB per file. Files upload only when you save. Camera videos are limited to 15 seconds.")
        }
        .disabled(busy || uncertainSave)
    }

    private func mediaSourceButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Image(systemName: "plus.circle").font(.subheadline)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!canPickMedia)
    }

    @MainActor private func prepareCamera(_ mode: GoaliathComposerCameraMode) async {
        guard canPickMedia else { return }
        mediaError = nil; cameraSettingsAvailable = false
        let kind = mode == .photo ? "image" : "video"
        guard attachments.items.filter({ $0.kind == kind }).count < GoaliathComposerMediaFormat.maxPerKind else {
            mediaError = GoaliathComposerMediaError.tooManyOfType.localizedDescription; return
        }
        guard UIImagePickerController.isSourceTypeAvailable(.camera),
              UIImagePickerController.availableMediaTypes(for: .camera)?.contains(mode.mediaType) == true else {
            mediaError = "Camera capture is unavailable on this device. Use Photos or Files instead. Test capture on a physical iPhone."
            return
        }
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String != nil,
              mode != .video || Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") as? String != nil else {
            mediaError = "Camera privacy descriptions are missing from Info.plist. Apply the included camera setup instructions."
            return
        }
        // Keep the draft stable while the system permission prompt is open.
        let viewer = draftViewer
        busy = true; mediaStatus = "Checking camera access…"
        defer { busy = false; mediaStatus = nil }
        guard await requestCapturePermission(.video) else {
            cameraSettingsAvailable = true
            mediaError = "Camera access is not allowed. Allow Camera in Settings to take a photo or video."
            return
        }
        if mode == .video {
            guard await requestCapturePermission(.audio) else {
                cameraSettingsAvailable = true
                mediaError = "Microphone access is not allowed. Allow Microphone in Settings to record video with sound."
                return
            }
        }
        guard canStageMedia, draftViewer == viewer, attachments.remaining > 0, !_Concurrency.Task<Never, Never>.isCancelled else { return }
        cameraMode = mode
    }

    private func requestCapturePermission(_ type: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: type) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: type)
        case .denied, .restricted: return false
        @unknown default: return false
        }
    }

    @MainActor private func handleCameraCapture(_ result: Result<GoaliathComposerCapture, Error>) {
        // The camera's temporary movie URL is only guaranteed during its delegate
        // callback. Copy synchronously before dismissing the controller.
        defer { cameraMode = nil }
        guard cameraMode != nil, canPickMedia else { return }
        do {
            switch try result.get() {
            case .photo(let image):
                try attachments.addCapturedPhoto(image)
            case .video(let url):
                try attachments.add(url)
            }
            mediaError = nil
        } catch { mediaError = error.localizedDescription }
    }

    @MainActor private func importPhotos(_ items: [PhotosPickerItem], viewer: String?) async {
        mediaError = nil
        defer { photoItems = []; mediaStatus = nil; busy = false }
        var failures: [String] = []
        for (index, item) in items.enumerated() {
            guard attachments.remaining > 0 else { failures.append(GoaliathComposerMediaError.tooMany.localizedDescription); break }
            mediaStatus = "Preparing \(index + 1) of \(items.count)…"
            do {
                guard !item.supportedContentTypes.contains(where: { $0.conforms(to: .gif) }) else { throw GoaliathComposerMediaError.unsupported }
                guard let file = try await item.loadTransferable(type: GoaliathComposerImportedFile.self) else { throw GoaliathComposerMediaError.unreadable }
                defer { try? FileManager.default.removeItem(at: file.url) }
                guard canStageMedia, draftViewer == viewer else { throw CancellationError() }
                try attachments.add(file.url)
            } catch { failures.append(error.localizedDescription) }
        }
        if !failures.isEmpty { mediaError = Array(Set(failures)).sorted().joined(separator: "\n") }
    }
    @MainActor private func importFiles(_ urls: [URL], viewer: String?) async {
        mediaError = nil
        defer { mediaStatus = nil; busy = false }
        var failures: [String] = []
        for (index, url) in urls.enumerated() {
            guard attachments.remaining > 0 else { failures.append(GoaliathComposerMediaError.tooMany.localizedDescription); break }
            mediaStatus = "Preparing \(index + 1) of \(urls.count)…"
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            do {
                guard canStageMedia, draftViewer == viewer else { throw CancellationError() }
                try attachments.add(url)
            } catch { failures.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        if !failures.isEmpty { mediaError = failures.joined(separator: "\n") }
    }
    @MainActor private func uploadAttachments(viewer: String) async throws -> GoaliathMediaLinks {
        guard attachments.hasFiles else { return .init() }
        guard allowsUploads else { throw GoaliathComposerMediaError.audience }
        let privateStorage = scope == .privateOnly
        attachments.prepareUploads(privateStorage: privateStorage)
        let pending = attachments.items.filter { $0.uploadedURL == nil }
        for (index, item) in pending.enumerated() {
            mediaStatus = "Uploading \(index + 1) of \(pending.count)…"
            let response = try await live.composerUploadMedia(fileURL: item.fileURL, expectedViewer: viewer, scope: scope)
            try attachments.recordUpload(item.id, url: response.url, kind: response.kind, privateStorage: privateStorage)
        }
        return try attachments.uploadedLinks()
    }
    @ViewBuilder private var tokenSections: some View {
        Section {
            HStack { Label("Available tokens", systemImage: "circle.hexagongrid.fill"); Spacer(); Text(balance.formatted()).font(.title2.bold()).monospacedDigit() }
            Picker("Tokens", selection: $tokenMode) {
                Text("Send").tag(ComposerTokenMode.send)
                Text("Buy").tag(ComposerTokenMode.buy)
            }.pickerStyle(.segmented).disabled(busy || giftAttempt != nil)
        }
        if tokenMode == .buy {
            Section("Buy tokens") {
                Label("Purchases coming soon", systemImage: "cart").font(.headline)
                Text("Token packs and prices will appear once in-app purchases are configured. No payment will be taken here.").font(.subheadline).foregroundStyle(muted)
                Button("Buy tokens (not available)") {}.disabled(true)
            }
        } else {
            Section("Recipient") {
                if let recipient { Label("Sending to \(recipient.name)", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                TextField("Search your connections", text: $recipientSearch)
                if loadingRecipients { ProgressView("Loading connections…") }
                else if let recipientError { Text(recipientError).font(.footnote).foregroundStyle(.red); Button("Try again") { recipientRetry &+= 1 } }
                else if recipients.isEmpty { Text("No eligible connections match this search.").font(.footnote).foregroundStyle(muted) }
                else {
                    ForEach(recipients) { member in
                        Button { recipient = member; problem = nil } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(member.name).foregroundStyle(ink)
                                    if !member.username.isEmpty { Text("@\(member.username)").font(.caption).foregroundStyle(muted) }
                                }
                                Spacer(); Image(systemName: recipient?.id == member.id ? "checkmark.circle.fill" : "circle").foregroundStyle(accent)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            .disabled(busy || giftAttempt != nil)
            .task(id: "\(live.profile?.userId ?? "")|\(recipientSearch)|\(recipientRetry)") { await loadRecipients() }
            Section("Your gift") {
                TextField("Number of tokens", text: $amount).keyboardType(.numberPad)
                HStack {
                    ForEach([5, 10, 25, 50, 100], id: \.self) { number in
                        Button { amount = String(number) } label: { Text("\(number)").font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 7) }
                            .buttonStyle(.bordered).tint(amount == String(number) ? accent : muted).disabled(number > balance)
                    }
                }
                TextField("Add a message (optional)", text: $message, axis: .vertical).lineLimit(2...5)
                Text("1–500 tokens per gift. Daily transfer limits also apply. Only accepted connections can receive gifts.").font(.caption).foregroundStyle(muted)
            }.disabled(busy || giftAttempt != nil)
            if giftAttempt != nil { Section { Text("Transfer not confirmed. Retry uses the same transfer ID, so the server cannot debit this gift twice.").font(.footnote).foregroundStyle(.orange) } }
        }
    }
    private var submitLabel: String {
        switch option {
        case .request: return "Review & publish request"
        case .tip: return "Review & publish tip"
        case .suggestion: return "Review & publish suggestion"
        case .activity: return spotter == nil ? (needsAudienceReview ? "Review & add activity" : "Add to my schedule") : "Book workout"
        case .tokens: return giftAttempt == nil ? "Review gift" : "Retry same gift"
        case .goal: return "Add goals"
        }
    }
    private var submitSection: some View {
        Section {
            Button {
                if option == .tokens && giftAttempt == nil { confirmGift = true }
                else if needsAudienceReview { audienceConfirmed = false; reviewAudience = true }
                else { _Concurrency.Task { await submit() } }
            } label: {
                HStack { if busy { ProgressView().tint(.white) }; Text(busy ? (mediaStatus ?? "Saving…") : submitLabel).fontWeight(.bold) }
                    .frame(maxWidth: .infinity).padding(.vertical, 7)
            }.buttonStyle(.borderedProminent).tint(accent).disabled(!canSubmit)
            if uncertainSave { Button("Close and check saved items", action: onDone).font(.footnote) }
            else if !canSubmit && !busy && option != .tokens {
                Text(!mediaValid ? "Attachments cannot be published to this audience yet. Review public sharing or remove them." : "Complete the required details and choose a valid time.")
                    .font(.caption).foregroundStyle(muted)
            }
        }
    }

    private func clean(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func lines(_ value: String) -> [String] { value.components(separatedBy: .newlines).map(clean).filter { !$0.isEmpty } }
    private func resetActivityType() {
        clearSpotter(); chosenCatalog = nil; catalog = []; catalogSearch = ""; title = ""; details = ""; problem = nil; scope = privateScheduleEntry ? .privateOnly : .everyone; area = ""
    }
    private func clearSpotter() {
        if spotter != nil { title = ""; details = ""; location = ""; scope = privateScheduleEntry ? .privateOnly : .everyone; area = "" }
        spotter = nil; bookingKey = UUID().uuidString
    }
    private func selectSpotter(_ offer: SpotterOffering) {
        // Keep the source selector unchanged so its onChange cannot clear a just-selected offering.
        spotter = offer; chosenCatalog = nil; bookingKey = UUID().uuidString
        title = offer.title; details = offer.description; scope = .privateOnly
        if let start = offer.startsAt, offer.isScheduledClass { startsAt = start }
        if let end = offer.endsAt, offer.isScheduledClass { endsAt = end; hasEnd = true }
        else { endsAt = startsAt.addingTimeInterval(30 * 60); hasEnd = true }
    }
    @MainActor private func loadCatalog() async {
        guard !live.isPreviewMode, live.profile != nil else { return }
        loadingCatalog = true; catalogError = nil
        do {
            try await _Concurrency.Task.sleep(for: .milliseconds(250))
            let items = try await live.composerActivities(kind: type.rawValue, search: String(catalogSearch.prefix(120)))
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            catalog = items; loadingCatalog = false
        } catch {
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            catalog = []; catalogError = error.localizedDescription; loadingCatalog = false
        }
    }
    @MainActor private func loadRecipients() async {
        guard !live.isPreviewMode, live.profile != nil else { return }
        loadingRecipients = true; recipientError = nil
        do {
            try await _Concurrency.Task.sleep(for: .milliseconds(250))
            let members = try await live.composerGiftRecipients(search: String(recipientSearch.prefix(120)))
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            recipients = members; loadingRecipients = false
        } catch {
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            recipients = []; recipientError = error.localizedDescription; loadingRecipients = false
        }
    }
    @MainActor private func submit() async {
        guard canSubmit, let viewer = live.profile?.userId else { return }
        busy = true; problem = nil; mediaError = nil
        defer { busy = false; mediaStatus = nil }
        let media: GoaliathMediaLinks
        // Upload failures occur before any content mutation. Allow a retry and
        // reuse successful upload URLs without sending those files again.
        do {
            media = try await uploadAttachments(viewer: viewer)
            guard live.profile?.userId == viewer else { throw CancellationError() }
        } catch {
            mediaError = "Upload not completed. No content was saved. \(error.localizedDescription)"
            return
        }
        mediaStatus = nil
        let visibility = GoaliathLiveStore.scope(scope)
        let previouslyUnconfirmedGift = giftAttempt != nil
        do {
            switch option {
            case .request, .tip:
                try await live.composerCreatePost(.init(type: option.rawValue, subject: cleanTitle, body: cleanDetails, scope: visibility,
                    areaName: audienceArea, expiresAt: hasExpiry ? expiry : nil, goalId: option == .request && !goalId.isEmpty ? goalId : nil,
                    image_urls: media.image_urls, video_urls: media.video_urls, gif_urls: media.gif_urls), expectedViewer: viewer)
                success = option == .request ? "Request saved" : "Tip saved"
            case .suggestion:
                try await live.composerCreateSuggestion(.init(kind: type.rawValue, title: cleanTitle, description: cleanDetails, durationMinutes: duration,
                    steps: parsedSteps, scope: visibility, areaName: audienceArea, image_urls: media.image_urls, video_urls: media.video_urls, gif_urls: media.gif_urls), expectedViewer: viewer)
                success = "Suggestion saved"
            case .activity:
                if let spotter {
                    let response = try await live.composerBookSpotter(.init(offeringId: spotter.id, startsAt: startsAt, endsAt: hasEnd ? endsAt : nil), key: bookingKey)
                    success = response.booking.status == "pending_external" ? "Partner booking pending — confirm with the venue" : "Workout booked and added to your schedule"
                } else {
                    try await live.composerCreateActivity(.init(kind: type == .other ? "activity" : type.rawValue, sourceId: chosenCatalog?.id, title: cleanTitle, details: cleanDetails, startsAt: startsAt,
                        endsAt: hasEnd ? endsAt : nil, location: clean(location), shareConfirmed: needsAudienceReview && scope != .privateOnly, scope: visibility, areaName: audienceArea,
                        image_urls: media.image_urls, video_urls: media.video_urls, gif_urls: media.gif_urls), expectedViewer: viewer)
                    success = "Activity added to your schedule"
                }
            case .tokens:
                guard let input = giftAttempt ?? giftInput else { return }
                giftAttempt = input
                let response = try await live.composerSendGift(input, key: giftKey)
                giftAttempt = nil
                success = "Sent \(response.tokenCount) tokens to \(recipient?.name ?? "your connection")"
            case .goal: return
            }
            attachments.removeAll()
        } catch {
            let definitiveRejection = (error as? GoaliathAPIError).map { (400..<500).contains($0.status) } ?? false
            if option == .tokens {
                // Unknown results retain the original payload and idempotency key.
                if definitiveRejection && !previouslyUnconfirmedGift && error.localizedDescription != "Idempotency key already used for a different gift" {
                    giftAttempt = nil; giftKey = UUID().uuidString
                }
                problem = error.localizedDescription
            } else if !definitiveRejection {
                // Existing post/suggestion/timeline endpoints are not idempotent. Do not invite duplicate writes.
                uncertainSave = true
                problem = "Save not confirmed. Check your saved items before creating another. \(error.localizedDescription)"
            } else { problem = error.localizedDescription }
        }
    }
}
