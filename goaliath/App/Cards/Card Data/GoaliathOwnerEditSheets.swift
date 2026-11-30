import SwiftUI

/// Shared owner-only editor. The parent checks the authenticated owner and
/// persists through the member-specific API; the sheet never writes locally.
struct GoaliathOwnerPostEditSheet: View {
    let kind: String
    let initialSubject: String
    let initialBody: String
    let initialExpiry: String
    let onSave: (String, String, Date?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var subject: String
    @State private var details: String
    @State private var expires: Bool
    @State private var expiry: Date

    init(kind: String, subject: String, body: String, expiresAt: String,
         onSave: @escaping (String, String, Date?) -> Void) {
        self.kind = kind
        initialSubject = subject
        initialBody = body
        initialExpiry = expiresAt
        self.onSave = onSave
        let date = ISO8601DateFormatter().date(from: expiresAt)
        _subject = State(initialValue: subject)
        _details = State(initialValue: body)
        _expires = State(initialValue: date != nil)
        _expiry = State(initialValue: max(date ?? Date().addingTimeInterval(7 * 86400), Date().addingTimeInterval(120)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("\(kind.capitalized) details") {
                    TextField("Title", text: $subject)
                    TextField("Description", text: $details, axis: .vertical)
                        .lineLimit(3...7)
                }
                Section("Availability") {
                    Toggle("Set expiration", isOn: $expires)
                    if expires { DatePicker("Expires", selection: $expiry, in: Date()..., displayedComponents: [.date, .hourAndMinute]) }
                }
                Section {
                    Text("Changes are visible to people who can view this \(kind).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Edit \(kind.capitalized)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(subject.trimmingCharacters(in: .whitespacesAndNewlines), details, expires ? expiry : nil)
                        dismiss()
                    }
                    .disabled(subject.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 || (expires && expiry <= Date()))
                }
            }
        }
    }
}

struct GoaliathOwnerSuggestionEditSheet: View {
    let kind: GoaliathSuggestionKind
    let onSave: (String, String, GoaliathMediaLinks) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var details: String
    @State private var images: String
    @State private var videos: String
    private let preservedGIFURLs: [String]

    init(kind: GoaliathSuggestionKind, title: String, description: String, media: GoaliathMediaLinks,
         onSave: @escaping (String, String, GoaliathMediaLinks) -> Void) {
        self.kind=kind
        self.onSave=onSave
        _title=State(initialValue:title)
        _details=State(initialValue:description)
        _images=State(initialValue:media.image_urls.joined(separator:"\n"))
        _videos=State(initialValue:media.video_urls.joined(separator:"\n"))
        preservedGIFURLs = media.gif_urls
    }
    private func urls(_ text: String) -> [String] {
        text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
    private var media: GoaliathMediaLinks {
        GoaliathMediaLinks(image_urls:urls(images),video_urls:urls(videos),gif_urls:preservedGIFURLs)
    }
    private var isValid: Bool {
        let m=media
        return title.trimmingCharacters(in:.whitespacesAndNewlines).count >= 2 && m.total <= 12 &&
            m.image_urls.count<=8 && m.video_urls.count<=8 && m.gif_urls.count<=8 &&
            (m.image_urls+m.video_urls+m.gif_urls).allSatisfy { $0.hasPrefix("https://") }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Suggestion") {
                    TextField("Title", text:$title)
                    TextField("Description", text:$details, axis:.vertical).lineLimit(3...7)
                }
                Section("Media links — one HTTPS URL per line") {
                    TextField("Image URLs", text:$images, axis:.vertical).lineLimit(2...5)
                    TextField("Video URLs", text:$videos, axis:.vertical).lineLimit(2...5)

                    Text("Up to 12 total attachments, maximum 8 photos or 8 videos. Existing hidden attachments count toward the total.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Update \(kind.displayName)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(title.trimmingCharacters(in:.whitespacesAndNewlines), details, media); dismiss() }
                        .disabled(!isValid)
                }
            }
        }
    }
}

struct GoaliathOwnerActivityEditSheet: View {
    let onSave: (String, String, Date, Date?, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var details: String
    @State private var starts: Date
    @State private var ends: Date
    @State private var hasEnd: Bool
    @State private var location: String
    let sharingNotice: Bool

    init(title: String, details: String, startsAt: Date, endsAt: Date?, location: String, sharingNotice: Bool = false,
         onSave: @escaping (String, String, Date, Date?, String) -> Void) {
        self.onSave=onSave
        self.sharingNotice=sharingNotice
        _title=State(initialValue:title)
        _details=State(initialValue:details)
        _starts=State(initialValue:startsAt)
        _ends=State(initialValue:endsAt ?? startsAt.addingTimeInterval(3600))
        _hasEnd=State(initialValue:endsAt != nil)
        _location=State(initialValue:location)
    }
    var body: some View {
        NavigationStack {
            Form {
                if sharingNotice { Section { Label("This activity is shared. Saved changes to its details, time and location are visible to the selected audience.", systemImage: "eye").font(.footnote) } }
                Section("Activity details") {
                    TextField("Activity", text:$title)
                    TextField("Details", text:$details, axis:.vertical).lineLimit(3...6)
                    TextField("Location", text:$location)
                }
                Section("Schedule") {
                    DatePicker("Starts", selection:$starts)
                    Toggle("End time", isOn:$hasEnd)
                    if hasEnd { DatePicker("Ends", selection:$ends, in:starts...) }
                }
            }
            .navigationTitle("Edit activity")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("Save") {onSave(title.trimmingCharacters(in:.whitespacesAndNewlines),details,starts,hasEnd ? ends:nil,location);dismiss()}
                        .disabled(title.trimmingCharacters(in:.whitespacesAndNewlines).count < 2 || (hasEnd && ends <= starts))
                }
            }
        }
    }
}
