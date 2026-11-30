import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct GoaliathChatThreadView: View {
    @ObservedObject var store: GoaliathChatStore
    let conversationId: String
    @State private var messageDraft = ""
    @StateObject private var attachments = GoaliathComposerMediaStore()
    @State private var showingAttachments = false
    @State private var showingFiles = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var busy = false
    @State private var importing = false
    @State private var problem: String?
    @State private var draftViewer: String?
    @FocusState private var isTyping: Bool

    private var thread: GoaliathChatConversation? { store.conversation(conversationId) }
    private var messages: [GoaliathChatMessage] { thread?.messages.sorted(by: { $0.sentAt < $1.sentAt }) ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            if let thread {
                header(thread)
                Divider()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(Array(messages.enumerated()), id: \.element.id) { index, msg in
                                if index == 0 || !Calendar.current.isDate(msg.sentAt, inSameDayAs: messages[index - 1].sentAt) {
                                    Text(msg.sentAt.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(GoaliathMenuStyle.muted)
                                        .padding(.top, 10)
                                }
                                bubble(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(15)
                    }
                    .onAppear {
                        if let last = messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                        store.markRead(conversationId)
                    }
                    .onChange(of: messages.count) { _ in
                        if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                composer
            } else {
                ContentUnavailableView("Conversation unavailable", systemImage: "bubble.left.and.bubble.right")
            }
        }
        .background(GoaliathMenuStyle.background.ignoresSafeArea())
        .navigationTitle(thread?.isSupport == true ? "Support" : "Conversation")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: store.currentUserId) {
            if draftViewer != store.currentUserId {
                draftViewer = store.currentUserId
                messageDraft = ""; attachments.removeAll(); problem = nil
            }
        }
        .sheet(isPresented: $showingAttachments) {
            NavigationStack {
                Form {
                    Section {
                        PhotosPicker(selection: $photos, maxSelectionCount: max(1, attachments.remaining), matching: .any(of: [.images, .videos])) {
                            Label("Choose photos or videos", systemImage: "photo.on.rectangle")
                        }.disabled(attachments.remaining == 0 || importing || busy)
                        Button { showingFiles = true } label: { Label("Browse files", systemImage: "folder") }
                            .disabled(attachments.remaining == 0 || importing || busy)
                        ForEach(attachments.items) { item in
                            GoaliathComposerAttachmentRow(item: item, remove: { attachments.remove(item.id) })
                        }
                    } footer: { Text("Files are staged on your device and uploaded to private Storage only when you send. Conversation participants receive temporary access links. Up to 12 files, 16 MB each.") }
                    if importing { ProgressView("Preparing attachments…") }
                    if let problem { Text(problem).foregroundStyle(.red) }
                }
                .navigationTitle("Private attachments")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingAttachments = false }.disabled(importing) } }
                .fileImporter(isPresented: $showingFiles, allowedContentTypes: [.image, .movie], allowsMultipleSelection: true) { result in
                    do {
                        guard draftViewer == store.currentUserId else { return }
                        for url in try result.get() {
                            let accessed = url.startAccessingSecurityScopedResource()
                            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                            try attachments.add(url)
                        }
                    } catch { problem = error.localizedDescription }
                }
                .onChange(of: photos) { selected in
                    guard !selected.isEmpty, !importing else { return }
                    let viewer = draftViewer
                    importing = true
                    _Concurrency.Task { @MainActor in
                        defer { importing = false; photos = [] }
                        for item in selected {
                            do {
                                if let file = try await item.loadTransferable(type: GoaliathComposerImportedFile.self) {
                                    defer { try? FileManager.default.removeItem(at: file.url) }
                                    guard draftViewer == viewer, store.currentUserId == viewer else { throw CancellationError() }
                                    try attachments.add(file.url)
                                }
                            } catch { problem = error.localizedDescription }
                        }
                    }
                }
            }
        }
    }

    private func header(_ thread: GoaliathChatConversation) -> some View {
        HStack(spacing: 11) {
            GoaliathMenuAvatar(name: thread.participantName, size: 42,
                               tint: thread.isSupport ? GoaliathMenuStyle.green : GoaliathMenuStyle.accent)
            VStack(alignment: .leading, spacing: 3) {
                Text(thread.participantName).font(.headline).foregroundStyle(GoaliathMenuStyle.ink)
                Text(thread.isSupport ? "Goaliath help team" : "\(thread.participantRole) · \(thread.participantLocation)")
                    .font(.caption).foregroundStyle(GoaliathMenuStyle.muted)
            }
            Spacer()
        }
        .padding(.horizontal, 15).padding(.vertical, 10)
        .background(.white)
    }

    private func bubble(_ message: GoaliathChatMessage) -> some View {
        let mine = message.senderId == store.currentUserId
        return HStack {
            if mine { Spacer(minLength: 55) }
            VStack(alignment: .trailing, spacing: 5) {
                if !message.body.isEmpty { Text(message.body)
                    .font(.system(size: 15))
                    .foregroundStyle(mine ? Color.white : GoaliathMenuStyle.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(message.image_urls ?? [], id: \.self) { link in
                    GoaliathAttachmentPreview(source: link, video: false)
                }
                ForEach(message.video_urls ?? [], id: \.self) { link in
                    GoaliathAttachmentPreview(source: link, video: true)
                }
                Text(message.sentAt.formatted(.dateTime.hour().minute()))
                    .font(.caption2)
                    .foregroundStyle(mine ? .white.opacity(0.8) : GoaliathMenuStyle.muted)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .fixedSize(horizontal: false, vertical: true)
            .background(mine ? GoaliathMenuStyle.accent : Color.white,
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .frame(maxWidth: 290)
            if !mine { Spacer(minLength: 55) }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
            if busy { ProgressView("Sending…").font(.caption) }
            HStack(alignment: .bottom, spacing: 10) {
                Button { showingAttachments = true } label: {
                    Label(attachments.hasFiles ? "\(attachments.items.count)" : "", systemImage: "paperclip").font(.title3)
                }.accessibilityLabel("Add private photos or videos").disabled(busy || importing || store.isUsingSampleConversations)
                TextField("Write a message…", text: $messageDraft, axis: .vertical)
                    .lineLimit(1...4).focused($isTyping)
                    .padding(.horizontal, 14).padding(.vertical, 11)
                    .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    .submitLabel(.send).onSubmit(send).disabled(busy)
                Button(action: send) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 42, height: 42).background(GoaliathMenuStyle.green, in: Circle())
                }.disabled(!canSend).opacity(canSend ? 1 : 0.5).accessibilityLabel("Send message")
            }
        }.padding(12).background(.regularMaterial)
    }
    private var canSend: Bool {
        !busy && !importing && !store.isUsingSampleConversations && draftViewer == store.currentUserId &&
        (!messageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachments.hasFiles)
    }
    private func send() {
        guard canSend, let viewer = draftViewer else { return }
        busy = true; problem = nil
        let body = messageDraft
        _Concurrency.Task { @MainActor in
            defer { busy = false }
            do {
                attachments.prepareUploads(privateStorage: true)
                for item in attachments.items where item.uploadedURL == nil {
                    let uploaded = try await store.uploadAttachment(item.fileURL, expectedViewer: viewer)
                    guard draftViewer == viewer else { throw CancellationError() }
                    try attachments.recordUpload(item.id, url: uploaded.url, kind: uploaded.kind, privateStorage: true)
                }
                let media = try attachments.uploadedLinks()
                try await store.sendConfirmed(body, in: conversationId, media: media, expectedViewer: viewer)
                if draftViewer == viewer { messageDraft = ""; attachments.removeAll() }
            } catch { if draftViewer == viewer { problem = error.localizedDescription } }
        }
    }
}
