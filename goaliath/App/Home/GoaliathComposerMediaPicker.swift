import SwiftUI
import Combine
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable
import UIKit
import ImageIO
import AVKit

/// Preserve the current photo/video representation. Unsupported file signatures
/// are rejected before copying; GIF support can be restored in a later release.
nonisolated struct GoaliathComposerImportedFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try copy(received.file)
        }
        FileRepresentation(importedContentType: .movie) { received in
            try copy(received.file)
        }
    }
    private static func copy(_ source: URL) throws -> Self {
        let info = try GoaliathComposerMediaFormat.inspect(source)
        let target = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension(info.format.fileExtension)
        do {
            try FileManager.default.copyItem(at: source, to: target)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: target.path)
            return .init(url: target)
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }
}

struct GoaliathComposerAttachment: Identifiable {
    let id: UUID
    let fileURL: URL
    let format: GoaliathComposerMediaFormat
    let size: Int64
    let thumbnail: UIImage?
    var uploadedURL: String?
    var uploadedPrivately: Bool? = nil
    var kind: String { format.kind }
    var label: String { kind == "video" ? "Video" : "Photo" }
    var icon: String { kind == "video" ? "play.rectangle.fill" : "photo" }
}

/// Per-draft files; never saved to the account or uploaded during selection.
@MainActor
final class GoaliathComposerMediaStore: ObservableObject {
    @Published private(set) var items: [GoaliathComposerAttachment] = []
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("goaliath-composer-\(UUID().uuidString)", isDirectory: true)

    deinit { try? FileManager.default.removeItem(at: directory) }

    var remaining: Int { max(0, GoaliathComposerMediaFormat.maxTotal - items.count) }
    var hasFiles: Bool { !items.isEmpty }

    func add(_ source: URL) throws {
        guard remaining > 0 else { throw GoaliathComposerMediaError.tooMany }
        let info = try GoaliathComposerMediaFormat.inspect(source)
        guard items.filter({ $0.kind == info.format.kind }).count < GoaliathComposerMediaFormat.maxPerKind else { throw GoaliathComposerMediaError.tooManyOfType }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        let id = UUID()
        let target = directory.appendingPathComponent(id.uuidString).appendingPathExtension(info.format.fileExtension)
        do {
            try FileManager.default.copyItem(at: source, to: target)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: target.path)
            // Downsample photos. Never decode full-size originals for the preview.
            let thumbnail: UIImage?
            if info.format.kind != "video", let source = CGImageSourceCreateWithURL(target as CFURL, nil),
               let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                   kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceCreateThumbnailWithTransform: true,
                   kCGImageSourceThumbnailMaxPixelSize: 180
               ] as CFDictionary) {
                thumbnail = UIImage(cgImage: image)
            } else { thumbnail = nil }
            items.append(.init(id: id, fileURL: target, format: info.format, size: info.size, thumbnail: thumbnail, uploadedURL: nil))
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }
    /// Camera photos are encoded locally as JPEG and then follow the same
    /// signature/size checks and protected draft storage as imported photos.
    func addCapturedPhoto(_ image: UIImage) throws {
        guard remaining > 0 else { throw GoaliathComposerMediaError.tooMany }
        guard items.filter({ $0.kind == "image" }).count < GoaliathComposerMediaFormat.maxPerKind else {
            throw GoaliathComposerMediaError.tooManyOfType
        }
        // Downscale only very large captures, preserve the aspect ratio, and
        // normalize orientation. The native camera does not write to Photos.
        let width = image.size.width * image.scale
        let height = image.size.height * image.scale
        guard width > 0, height > 0 else { throw GoaliathComposerMediaError.unreadable }
        let factor = min(1, 2560 / max(width, height))
        let size = CGSize(width: max(1, floor(width * factor)), height: max(1, floor(height * factor)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = resized.jpegData(compressionQuality: 0.85) else { throw GoaliathComposerMediaError.unreadable }
        guard Int64(data.count) <= GoaliathComposerMediaFormat.maxBytes else { throw GoaliathComposerMediaError.tooLarge }
        let target = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        defer { try? FileManager.default.removeItem(at: target) }
        try data.write(to: target, options: [.atomic, .completeFileProtection])
        try add(target)
    }

    func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        try? FileManager.default.removeItem(at: item.fileURL)
    }
    func removeAll() {
        items = []
        try? FileManager.default.removeItem(at: directory)
    }
    // A retry can reuse an upload only if its Storage mode still matches.
    // Never reuse a private object in shared content, or vice versa.
    func prepareUploads(privateStorage: Bool) {
        for index in items.indices where items[index].uploadedPrivately != privateStorage {
            items[index].uploadedURL = nil
            items[index].uploadedPrivately = nil
        }
    }
    func recordUpload(_ id: UUID, url: String, kind: String, privateStorage: Bool = false) throws {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].kind == kind,
              let parsed = URLComponents(string: url), parsed.scheme == "https", parsed.host?.isEmpty == false,
              parsed.user == nil, parsed.password == nil, parsed.fragment == nil else { throw GoaliathComposerMediaError.invalidUpload }
        items[index].uploadedURL = url
        items[index].uploadedPrivately = privateStorage
    }
    func uploadedLinks() throws -> GoaliathMediaLinks {
        var result = GoaliathMediaLinks()
        for item in items {
            guard let url = item.uploadedURL else { throw GoaliathComposerMediaError.invalidUpload }
            switch item.kind {
            case "image": result.image_urls.append(url)
            case "video": result.video_urls.append(url)
            default: throw GoaliathComposerMediaError.invalidUpload
            }
        }
        return result
    }
}

struct GoaliathComposerAttachmentRow: View {
    let item: GoaliathComposerAttachment
    let remove: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let thumbnail = item.thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10).fill(Color(hex: "EDF6F9"))
                        Image(systemName: item.icon).font(.title2).foregroundStyle(Color(hex: "526FA5"))
                    }
                }
            }
            .frame(width: 56, height: 56).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.label).font(.subheadline.weight(.semibold))
                Text(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)).font(.caption).foregroundStyle(.secondary)
                if item.uploadedURL != nil { Label("Uploaded", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green) }
            }
            Spacer()
            Button(role: .destructive, action: remove) {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
            }.buttonStyle(.borderless).accessibilityLabel("Remove \(item.label)")
        }
    }
}


/// Member-private files get a newly authorized signed URL when viewed or retried.
/// Public URLs and historical administrator media continue to use their existing URL.
struct GoaliathActivityAttachments: View {
    let media: GoaliathMediaLinks
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(media.image_urls, id: \.self) { GoaliathAttachmentPreview(source: $0, video: false) }
                ForEach(media.video_urls, id: \.self) { GoaliathAttachmentPreview(source: $0, video: true) }
            }
        }
    }
}

struct GoaliathAttachmentPreview: View {
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var resolved: URL?
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var loading = false
    @State private var reload = UUID()
    let source: String
    let video: Bool
    private var memberPrivate: Bool {
        guard let url = URL(string: source), url.scheme == "https" else { return false }
        return url.path.contains("/storage/v1/object/") && url.path.contains("/member-uploads/")
    }
    var body: some View {
        VStack(spacing: 4) {
            if loading { ProgressView() }
            else if failed {
                Button("Retry attachment") { reload = UUID() }.font(.caption)
            } else if video {
                if let player { VideoPlayer(player: player).frame(width: 210, height: 145) }
            } else if let resolved {
                AsyncImage(url: resolved) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit()
                    case .failure: Button("Reload photo") { reload = UUID() }.font(.caption)
                    default: ProgressView()
                    }
                }.frame(width: 210, height: 145)
            }
            if memberPrivate && video && !failed && !loading {
                Button("Refresh video access") { reload = UUID() }.font(.caption2)
            }
        }
        .task(id: source + reload.uuidString + (live.profile?.userId ?? "")) {
            player?.pause(); player = nil; resolved = nil; failed = false; loading = true
            defer { loading = false }
            do {
                let link: String
                if memberPrivate {
                    guard let viewer = live.profile?.userId else { throw CancellationError() }
                    link = try await live.resolveMemberMedia(source, expectedViewer: viewer)
                    guard live.profile?.userId == viewer else { throw CancellationError() }
                } else { link = source }
                try _Concurrency.Task<Never, Never>.checkCancellation()
                guard let url = URL(string: link), url.scheme == "https" else { throw GoaliathComposerMediaError.invalidUpload }
                resolved = url
                if video { player = AVPlayer(url: url) }
            } catch is CancellationError {} catch { failed = true }
        }
        .onDisappear { player?.pause() }
    }
}
