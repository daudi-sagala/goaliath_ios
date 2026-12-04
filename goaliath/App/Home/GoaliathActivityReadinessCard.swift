import SwiftUI
import Foundation

extension GoaliathReadinessPrompt {
    var card: CardData {
        CardData(cardDataId: Self.cardID, cardDataTypeId: Self.cardType, cardDataTypeTitle: heading,
                 cardDataType: CardDataType(cardDataTypeId: Self.cardType, activity: nil, formData: nil, gift: nil, suggestedMeal: nil, message: nil, post: nil, task: nil, userStatus: nil, workout: nil),
                 title: question, description: reason, imageUrl: thumbnail, startHour: "", endHour: "")
    }
}

struct GoaliathActivityReadinessCardView: View {
    @EnvironmentObject private var live: GoaliathLiveStore
    let prompt: GoaliathReadinessPrompt
    let nextConfirmed: GoaliathReadinessCommitment?
    var onOpenSchedule: () -> Void
    @State private var customTitle = ""
    @State private var showCustom = false
    @State private var pending: GoaliathReadinessAction?
    @State private var working = false
    @State private var error: String?
    @State private var favoriteSaved = false
    private let accent = Color(hex: "526FA5")
    private let ink = Color(hex: "263B55")
    private var isPreparation: Bool { prompt.mode == "prepare" }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(prompt.heading).font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(ink)
                Spacer()
                Button(action: onOpenSchedule) { Image(systemName: "calendar").font(.title2).foregroundStyle(accent).padding(10) }
                    .buttonStyle(.plain).accessibilityLabel("Open My Schedule")
            }
            if !isPreparation, let nextConfirmed {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Already planned").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("\(nextConfirmed.title) · \(nextConfirmed.startsAt.formatted(date: .omitted, time: .shortened))").font(.subheadline.weight(.medium))
                    }
                }.padding(10).frame(maxWidth: .infinity, alignment: .leading).background(accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }
            Text(prompt.question).font(.system(.largeTitle, design: .rounded, weight: .bold)).foregroundStyle(ink).fixedSize(horizontal: false, vertical: true)
            if let parent = prompt.parent {
                Label("\(parent.title) · \(parent.startsAt.formatted(date: .abbreviated, time: .shortened))", systemImage: "calendar.badge.clock").font(.subheadline.weight(.medium)).foregroundStyle(accent)
            }
            if let a = prompt.activity {
                if let raw = a.imageUrls.first, let url = URL(string: raw), url.scheme == "https" {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() }
                        else { photoPlaceholder(a.kind) }
                    }.frame(height: 210).frame(maxWidth: .infinity).clipped().clipShape(RoundedRectangle(cornerRadius: 18))
                }
                if !isPreparation {
                    Text(a.title).font(.system(.title2, design: .rounded, weight: .bold)).foregroundStyle(ink)
                    if !a.description.isEmpty { Text(a.description).font(.subheadline).foregroundStyle(.secondary).lineLimit(4) }
                } else {
                    Text(a.description).font(.body).foregroundStyle(.secondary)
                }
                Label("\(a.startsAt.formatted(date: .abbreviated, time: .shortened)) · \(max(1, Int(a.endsAt.timeIntervalSince(a.startsAt) / 60))) min", systemImage: "clock")
                    .font(.subheadline.weight(.medium)).foregroundStyle(accent)
            }
            Text(prompt.reason).font(.subheadline).foregroundStyle(.secondary)
            if working { ProgressView().frame(maxWidth: .infinity) }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            if let pending, !working {
                Button { perform(pending.action, title: pending.title) } label: { Label("Retry last decision", systemImage: "arrow.clockwise").frame(maxWidth: .infinity).padding(8) }
                    .buttonStyle(.borderedProminent).tint(accent)
            } else if isPreparation {
                primary("I'm ready", "checkmark", "ready")
                if prompt.actions.contains("prepare") {
                    secondary(prompt.activity?.title ?? "Schedule preparation", "calendar.badge.plus", "prepare")
                }
                HStack { secondary("Later", "clock", "snooze"); secondary("Not needed", "xmark", "skip") }
            } else {
                primary("Let's do it", "checkmark", "accept")
                HStack { secondary("Another idea", "shuffle", "replace"); secondary("Later", "clock", "snooze") }
                if prompt.actions.contains("reserve") { secondary("Just reserve time", "clock.badge.checkmark", "reserve") }
                HStack {
                    Button("Choose my own") { customTitle = ""; showCustom = true }.buttonStyle(.borderless)
                    Spacer()
                    if prompt.actions.contains("favorite") {
                        Button { perform("favorite") } label: { Image(systemName: favoriteSaved ? "heart.fill" : "heart") }.buttonStyle(.borderless).accessibilityLabel("Remember this idea").disabled(favoriteSaved)
                    }
                    Button("Not today") { perform("skip") }.buttonStyle(.borderless)
                }.font(.subheadline.weight(.medium)).foregroundStyle(accent).disabled(working)
            }
            Label("Only you can see your plan.", systemImage: "lock.fill").font(.caption).foregroundStyle(.secondary)
        }
        .padding(16).background(.white, in: RoundedRectangle(cornerRadius: 24))
        .alert("Choose your own activity", isPresented: $showCustom) {
            TextField("Activity title", text: $customTitle)
            Button("Schedule") { perform("custom", title: customTitle) }.disabled(customTitle.trimmingCharacters(in: .whitespacesAndNewlines).count < 2)
            Button("Cancel", role: .cancel) { }
        } message: { Text("We'll reserve the suggested time for your activity.") }
    }
    private func photoPlaceholder(_ kind: String) -> some View {
        Image(systemName: kind == "meal" ? "fork.knife" : kind == "workout" ? "figure.run" : "checkmark.circle")
            .font(.system(size: 48)).foregroundStyle(accent).frame(maxWidth: .infinity, maxHeight: .infinity).background(accent.opacity(0.08))
    }
    private func primary(_ label: String, _ icon: String, _ action: String) -> some View {
        Button { perform(action) } label: { Label(label, systemImage: icon).font(.headline).frame(maxWidth: .infinity).padding(9) }
            .buttonStyle(.borderedProminent).tint(accent).disabled(working || !prompt.actions.contains(action))
    }
    private func secondary(_ label: String, _ icon: String, _ action: String) -> some View {
        Button { perform(action) } label: { Label(label, systemImage: icon).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(6) }
            .buttonStyle(.bordered).tint(accent).disabled(working || !prompt.actions.contains(action))
    }
    private func perform(_ action: String, title: String? = nil) {
        guard !working else { return }
        let request = pending ?? GoaliathReadinessAction(promptId: prompt.id, action: action, title: title)
        pending = request; working = true; error = nil
        _Concurrency.Task { @MainActor in
            defer { working = false }
            do {
                try await live.sendReadinessAction(request)
                pending = nil
                if action == "favorite" { favoriteSaved = true }
            } catch let api as GoaliathAPIError where (400..<500).contains(api.status) {
                pending = nil; error = api.localizedDescription
                await live.refreshReadiness()
            } catch is CancellationError { pending = nil }
            catch { self.error = "Could not confirm your decision. Retry to safely check whether it was saved." }
        }
    }
}

// No fabricated recommendation: show a manual entry or a retry when the server is unavailable.
extension GoaliathReadinessPrompt {
    static var fallbackCard: CardData {
        CardData(cardDataId: cardID, cardDataTypeId: cardType, cardDataTypeTitle: "What's Next?",
                 cardDataType: CardDataType(cardDataTypeId: cardType, activity: nil, formData: nil, gift: nil, suggestedMeal: nil, message: nil, post: nil, task: nil, userStatus: nil, workout: nil),
                 title: "Add next activity", description: "", imageUrl: "", startHour: "", endHour: "")
    }
}
struct GoaliathReadinessFallbackView: View {
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var showAdd = false
    @State private var adding = false
    var onOpenSchedule: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Text("What's Next?").font(.title2.bold()); Spacer(); Button(action: onOpenSchedule) { Image(systemName: "calendar") }.accessibilityLabel("Open My Schedule") }
            if live.readinessLoading { ProgressView("Finding your next activity…") }
            else if let error = live.readinessError {
                Text("Couldn't load your next activity.").font(.headline)
                #if DEBUG
                Text(error).font(.caption).foregroundStyle(.secondary)
                #endif
                Button("Retry") { _Concurrency.Task { await live.refreshReadiness() } }.buttonStyle(.bordered)
            } else {
                Text("What would you like to do next?").font(.title.bold())
                Text("Add an activity when you're ready.").foregroundStyle(.secondary)
            }
            Button { showAdd = true } label: { Label("Add activity", systemImage: "plus.circle").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).tint(Color(hex: "526FA5"))
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.white, in: RoundedRectangle(cornerRadius: 24))
        .sheet(isPresented: $showAdd, onDismiss: { _Concurrency.Task { await live.refreshReadiness() } }) {
            NavigationStack {
                GoaliathTimelineDetailsView(option: .activity, busy: $adding, onDone: { showAdd = false }, initialActivityDate: Date())
            }.interactiveDismissDisabled(adding)
        }
    }
}
