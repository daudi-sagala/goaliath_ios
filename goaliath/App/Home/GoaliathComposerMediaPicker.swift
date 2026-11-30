import SwiftUI
import Combine
import PhotosUI
import UniformTypeIdentifiers
import CoreTransferable
import UIKit
import ImageIO

/// Preserve the current representation, including an animated GIF when the
/// Photos provider supplies one. The Files picker is the original-file fallback.
nonisolated struct GoaliathComposerImportedFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .gif) { received in
            try copy(received.file)
        }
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
    var kind: String { format.kind }
    var label: String { kind == "gif" ? "GIF" : kind == "video" ? "Video" : "Photo" }
    var icon: String { kind == "gif" ? "livephoto" : kind == "video" ? "play.rectangle.fill" : "photo" }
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
            // Downsample photos/GIF first frames. Never decode full-size originals for the preview.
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
    func recordUpload(_ id: UUID, url: String, kind: String) throws {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].kind == kind,
              let parsed = URLComponents(string: url), parsed.scheme == "https", parsed.host?.isEmpty == false,
              parsed.user == nil, parsed.password == nil, parsed.fragment == nil else { throw GoaliathComposerMediaError.invalidUpload }
        items[index].uploadedURL = url
    }
    func uploadedLinks() throws -> GoaliathMediaLinks {
        var result = GoaliathMediaLinks()
        for item in items {
            guard let url = item.uploadedURL else { throw GoaliathComposerMediaError.invalidUpload }
            switch item.kind {
            case "image": result.image_urls.append(url)
            case "video": result.video_urls.append(url)
            case "gif": result.gif_urls.append(url)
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
