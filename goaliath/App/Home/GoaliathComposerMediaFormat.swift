import Foundation

/// Match the existing /v1/media/upload allowlist and its 16 MiB per-file limit.
/// Inspect bytes, not just a filename supplied by a photo/file provider.
nonisolated enum GoaliathComposerMediaFormat: String, Sendable {
    case jpeg, png, webp, heic, gif, mp4, mov, webm

    static let maxBytes: Int64 = 16 * 1024 * 1024
    static let maxTotal = 12
    static let maxPerKind = 8

    var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
    var kind: String {
        switch self {
        case .gif: return "gif"
        case .mp4, .mov, .webm: return "video"
        default: return "image"
        }
    }
    static func detect(_ data: Data) -> Self? {
        let bytes = Array(data.prefix(32))
        guard bytes.count >= 12 else { return nil }
        func ascii(_ range: Range<Int>) -> String { String(decoding: bytes[range], as: UTF8.self) }
        if bytes.starts(with: [0xff, 0xd8, 0xff]) { return .jpeg }
        if bytes.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) { return .png }
        if ["GIF87a", "GIF89a"].contains(ascii(0..<6)) { return .gif }
        if ascii(0..<4) == "RIFF", ascii(8..<12) == "WEBP" { return .webp }
        if bytes.starts(with: [0x1a, 0x45, 0xdf, 0xa3]) { return .webm }
        if ascii(4..<8) == "ftyp" {
            let brand = ascii(8..<12)
            if ["heic", "heix", "mif1", "msf1"].contains(brand) { return .heic }
            if brand == "qt  " { return .mov }
            if ["isom", "iso2", "iso4", "iso5", "iso6", "mp41", "mp42", "avc1", "M4V ", "MSNV", "dash"].contains(brand) { return .mp4 }
        }
        return nil
    }
    static func inspect(_ url: URL) throws -> (format: Self, size: Int64) {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size >= 12 else { throw GoaliathComposerMediaError.unreadable }
        guard Int64(size) <= maxBytes else { throw GoaliathComposerMediaError.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let header = try handle.read(upToCount: 32), let format = detect(header) else { throw GoaliathComposerMediaError.unsupported }
        return (format, Int64(size))
    }
}

nonisolated enum GoaliathComposerMediaError: LocalizedError {
    case unreadable, tooLarge, unsupported, tooMany, tooManyOfType, invalidUpload, audience, cameraUnavailable
    var errorDescription: String? {
        switch self {
        case .unreadable: return "This file could not be read. Choose it again."
        case .tooLarge: return "Each attachment must be 16 MB or smaller. Trim large videos before adding them."
        case .unsupported: return "Choose a JPEG, PNG, HEIC, WebP, GIF, MP4, MOV or WebM file."
        case .tooMany: return "You can attach up to 12 files in total."
        case .tooManyOfType: return "You can attach up to 8 photos, 8 videos or 8 GIFs of each type."
        case .invalidUpload: return "The upload service returned an unexpected media type or URL."
        case .cameraUnavailable: return "Camera capture is unavailable. Use Photos or Files instead."
        case .audience: return "Uploads are public. Choose Everyone or remove the attachments."
        }
    }
}

/// Staging is audience-independent; uploading is not. Keep this pure so the
/// important default-Private regression can be exercised without SwiftUI.
nonisolated enum GoaliathComposerMediaPolicy {
    static func canStage(supportsOwnMedia: Bool, uncertainSave: Bool,
                         draftViewer: String?, currentViewer: String?) -> Bool {
        supportsOwnMedia && !uncertainSave && draftViewer == currentViewer
    }
    static func canUpload(supportsOwnMedia: Bool, everyone: Bool) -> Bool {
        supportsOwnMedia && everyone
    }
    static func canPick(canStage: Bool, busy: Bool, remaining: Int) -> Bool {
        canStage && !busy && remaining > 0
    }
}
