import SwiftUI
import Foundation

/// An actionable prompt backed by the authenticated, visibility-filtered /v1/nudges API.
/// Neither viewing the tile nor completing the questionnaire publishes anything.
struct GoaliathOpportunityNudge: Codable, Identifiable, Equatable {
    let id: String
    let kind: String
    let title: String
    let prompt: String
    var goalId: String? = nil
    var goalTitle: String? = nil
    var goalCategory: String? = nil
    var sourcePostId: String? = nil
    var sourceTitle: String? = nil
    var sourceBody: String? = nil
    var scope: String? = nil
    var areaName: String? = nil
    var recipientId: String? = nil
    var recipientName: String? = nil

    var card: CardData {
        CardData(ownerId: nil, cardDataId: "nudge:\(id)", cardDataTypeId: "nudge",
                 cardDataTypeTitle: "Opportunity", cardDataType: CardDataType(
                    cardDataTypeId: "nudge", activity: nil, formData: nil, gift: nil,
                    suggestedMeal: nil, message: nil, post: nil, task: nil, userStatus: nil,
                    workout: nil, nudge: self),
                 title: title, description: prompt, imageUrl: "", startHour: "", endHour: "")
    }
}

private struct OpportunityGoalInput: Encodable {
    let title: String
    let description: String
    let category: String
    let targetValue: Int = 1
    let currentValue: Int = 0
    let unit: String = "goal"
    let isPublic: Bool
}
private struct OpportunityPostInput: Encodable {
    let type: String
    let subject: String
    let body: String
    let scope: String
    let goalId: String?
    let sourcePostId: String?
    let areaName: String?
}
private struct OpportunitySuggestionInput: Encodable {
    let kind: String
    let title: String
    let description: String
    let durationMinutes: Int
    let steps: [String]
    let sourcePostId: String
    let scope: String
    let areaName: String?
}
private struct OpportunityActionInput: Encodable { let id: String; let state: String }
struct GoaliathOpportunityNudgesResponse: Decodable { let nudges: [GoaliathOpportunityNudge] }
private struct OpportunitySuggestionResult: Decodable { let contentId: String; let kind: String }
private struct OpportunityActionResult: Decodable { let saved: Bool }

extension GoaliathLiveStore {
    func createNudgeGoal(title: String, description: String, category: String, isPublic: Bool) async throws -> UserGoal {
        guard !isPreviewMode else { throw GoaliathAPIError(status: 400, message: "Not available in preview mode") }
        let result: LiveGoalResult = try await api.request("v1/goals", method: "POST",
            body: OpportunityGoalInput(title: title, description: description, category: category, isPublic: isPublic))
        try await refreshProfile()
        return result.goal
    }

    func publishNudgePost(type: String, subject: String, body: String, scope: String,
                          goalId: String? = nil, sourcePostId: String? = nil,
                          areaName: String? = nil) async throws {
        guard !isPreviewMode else { throw GoaliathAPIError(status: 400, message: "Not available in preview mode") }
        let _: LivePostResult = try await api.request("v1/posts", method: "POST",
            body: OpportunityPostInput(type: type, subject: subject, body: body, scope: scope,
                goalId: goalId, sourcePostId: sourcePostId, areaName: areaName))
        try await refreshFeed()
    }

    func publishNudgeSuggestion(kind: String, title: String, description: String,
                                durationMinutes: Int, steps: [String], sourcePostId: String, scope: String, areaName: String?) async throws {
        guard !isPreviewMode else { throw GoaliathAPIError(status: 400, message: "Not available in preview mode") }
        let _: OpportunitySuggestionResult = try await api.request("v1/nudges/suggestions", method: "POST",
            body: OpportunitySuggestionInput(kind: kind, title: title, description: description,
                durationMinutes: durationMinutes, steps: steps, sourcePostId: sourcePostId, scope: scope, areaName: areaName))
        try await refreshFeed()
    }

    func updateNudge(_ nudge: GoaliathOpportunityNudge, state: String) async throws {
        guard !isPreviewMode else { throw GoaliathAPIError(status: 400, message: "Not available in preview mode") }
        let _: OpportunityActionResult = try await api.request("v1/nudges/action", method: "POST",
            body: OpportunityActionInput(id: nudge.id, state: state))
        try await refreshNudges()
    }
}

/// The nudge is shown inside the existing Home card strip, not as a blocking popup.
struct GoaliathOpportunityNudgeView: View {
    let nudge: GoaliathOpportunityNudge
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var showingFlow = false
    @State private var dismissing = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("GOALIATH OPPORTUNITY", systemImage: "sparkles")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color(hex: "526FA5"))
            Text(nudge.title)
                .font(.system(size: 29, weight: .bold, design: .rounded))
            Text(nudge.prompt)
                .foregroundStyle(.secondary)
            if nudge.kind == "tip" || nudge.kind == "suggestion" {
                Label("Based on a real request visible in your network", systemImage: "person.2")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                showingFlow = true
            } label: {
                Label(actionTitle, systemImage: "arrow.up.right")
                    .frame(maxWidth: .infinity).padding(12)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: "526FA5"))
            Button(dismissing ? "Saving..." : "Not now") {
                dismissing = true
                _Concurrency.Task { @MainActor in
                    defer { dismissing = false }
                    do { try await live.updateNudge(nudge, state: "snoozed") }
                    catch { errorText = error.localizedDescription }
                }
            }
            .disabled(dismissing)
            .frame(maxWidth: .infinity)
            .font(.footnote)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 22))
        .sheet(isPresented: $showingFlow) {
            NavigationStack {
                GoaliathNudgeFlow(nudge: nudge)
                    .environmentObject(live)
            }
        }
        .alert("Goaliath", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) { errorText = nil }
        } message: { Text(errorText ?? "Please try again") }
    }

    private var actionTitle: String {
        switch nudge.kind {
        case "goalRequest": return nudge.goalId == nil ? "Add a goal" : "Ask for help"
        case "tip": return "Offer a tip"
        case "suggestion": return "Make a suggestion"
        case "gift": return "Send a gift"
        default: return "Continue"
        }
    }
}

private struct GoaliathNudgeFlow: View {
    let nudge: GoaliathOpportunityNudge
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    @State private var stage = 0
    @State private var goalId: String?
    @State private var goalTitle = ""
    @State private var goalDescription = ""
    @State private var goalCategory = "personal"
    @State private var need = "Introductions or connections"
    @State private var postTitle = ""
    @State private var postBody = ""
    @State private var audience: TimelineVisibilityScope = .everyone
    @State private var area = ""
    @State private var goalAudience: TimelineVisibilityScope = .everyone
    @State private var draftViewer: String?
    @State private var initialized = false
    @State private var reviewAudience = false
    @State private var audienceConfirmed = false
    private var linkedAudience: TimelineVisibilityScope? { nudge.scope.flatMap(TimelineVisibilityScope.fromAPI) }
    private var needsReview: Bool { nudge.kind != "gift" && !(nudge.kind == "goalRequest" && stage == 1) }
    private var reviewingGoal: Bool { nudge.kind == "goalRequest" && stage == 0 }
    private var reviewingLinkedContent: Bool { nudge.kind == "tip" || nudge.kind == "suggestion" }
    @State private var suggestionKind = "task"
    @State private var suggestionMinutes = "15"
    @State private var suggestionSteps = ""
    @State private var giftCount = 1
    @State private var giftMessage = "Thanks for helping with my request!"
    @State private var saving = false
    @State private var errorText: String?

    private var goalNeeds: [String] {
        switch goalCategory {
        case "career", "financial":
            return ["Job referrals or introductions", "Income opportunities", "Advice from experienced people", "Training or mentoring", "Something else"]
        case "health":
            return ["Meal ideas", "Workout ideas", "A qualified professional", "Accountability or support", "Something else"]
        case "learning":
            return ["A mentor", "Learning materials", "Practice partners", "A course or workshop", "Something else"]
        case "social":
            return ["Introductions", "Local events or activities", "Advice from others", "Community recommendations", "Something else"]
        default:
            return ["Introductions or connections", "Information or advice", "Tools or resources", "Practical help", "Something else"]
        }
    }
    private let categories = ["personal", "career", "financial", "health", "learning", "social"]

    var body: some View {
        Form {
            if nudge.kind == "goalRequest" {
                if stage == 0 && goalId == nil { goalStep }
                else if stage == 1 { needStep }
                else { requestStep }
            } else if nudge.kind == "tip" { tipStep }
            else if nudge.kind == "suggestion" { suggestionStep }
            else if nudge.kind == "gift" { giftStep }
            Section {
                Button(saving ? "Saving..." : primaryLabel) {
                    if needsReview { audienceConfirmed = false; reviewAudience = true }
                    else { _Concurrency.Task { await advance() } }
                }
                    .disabled(saving || !canAdvance)
                    .frame(maxWidth: .infinity)
                    .fontWeight(.semibold)
                Button("Not now") { dismiss() }
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle("Goaliath opportunity")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .onAppear {
            guard !initialized else { return }; initialized = true; draftViewer = live.profile?.userId
            if nudge.kind == "goalRequest" {
                goalId = nudge.goalId
                goalTitle = nudge.goalTitle ?? ""
                goalCategory = nudge.goalCategory ?? "personal"
                stage = goalId == nil ? 0 : 1
                need = goalNeeds[0]
            } else {
                postTitle = ""
                if let linkedAudience { audience = linkedAudience; area = nudge.areaName ?? "" }
            }
        }
        .sheet(isPresented: $reviewAudience, onDismiss: {
            if audienceConfirmed { audienceConfirmed = false; _Concurrency.Task { await advance() } }
        }) {
            GoaliathAudienceReview(scope: reviewingGoal ? $goalAudience : $audience, area: $area,
                choices: reviewingGoal ? [.everyone, .privateOnly] : (reviewingLinkedContent ? [linkedAudience].compactMap { $0 }.filter { $0 != .privateOnly } : TimelineVisibilityScope.creationOptions(allowsPrivate: false)),
                extraNotice: reviewingLinkedContent ? "This contribution is linked to an existing request. Its audience cannot be widened or changed independently." : nil,
                inheritsAudience: reviewingLinkedContent,
                onConfirm: { audienceConfirmed = true; reviewAudience = false },
                onCancel: { audienceConfirmed = false; reviewAudience = false })
        }
        .alert("Unable to continue", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) { errorText = nil }
        } message: { Text(errorText ?? "Please try again") }
    }

    private var goalStep: some View {
        Group {
            Section("Start with your goal") {
                TextField("What do you want to achieve?", text: $goalTitle, axis: .vertical)
                    .lineLimit(2...4)
                TextField("Tell us a little more (optional)", text: $goalDescription, axis: .vertical)
                    .lineLimit(2...4)
                Picker("Goal category", selection: $goalCategory) {
                    ForEach(categories, id: \.self) { Text($0.capitalized).tag($0) }
                }
                Picker("Goal visibility", selection: $goalAudience) {
                    Text("Everyone").tag(TimelineVisibilityScope.everyone)
                    Text("Private").tag(TimelineVisibilityScope.privateOnly)
                }
                Text("Confirm who can see your goal before saving. The request has its own separate audience.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var needStep: some View {
        Group {
            Section("Your goal: \(goalTitle)") {
                Text("What's missing that someone else might help you find?")
                Picker("I need", selection: $need) {
                    ForEach(goalNeeds, id: \.self) { Text($0).tag($0) }
                }
                Text("Choose the closest option. You'll edit your exact request next.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var requestStep: some View {
        Group {
            Section("Review your request") {
                TextField("Request title", text: $postTitle, axis: .vertical).lineLimit(2...4)
                TextField("What specifically would help you?", text: $postBody, axis: .vertical).lineLimit(4...9)
                Picker("Who can see this request?", selection: $audience) {
                    ForEach(TimelineVisibilityScope.creationOptions(allowsPrivate: false)) { Text($0.title).tag($0) }
                }
                if audience.requiresArea { TextField(audience == .city ? "Your profile city" : "Your profile area", text: $area) }
                Text("Nothing is posted until you confirm the audience.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var tipStep: some View {
        Group {
            Section("A member is asking") {
                Text(nudge.prompt)
                Text(nudge.sourceBody ?? "").foregroundStyle(.secondary)
            }
            Section("Share what you know") {
                TextField("Tip title", text: $postTitle, axis: .vertical).lineLimit(2...3)
                TextField("Your helpful tip", text: $postBody, axis: .vertical).lineLimit(4...10)
                Text("Your tip uses the request's original audience. Only share your own knowledge or information you have permission to share.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var suggestionStep: some View {
        Group {
            Section("A real network need") { Text(nudge.prompt) }
            Section("Share an actionable suggestion") {
                Picker("Suggestion type", selection: $suggestionKind) {
                    Text("Task").tag("task")
                    Text("Meal").tag("suggestedMeal")
                    Text("Workout").tag("workout")
                }
                TextField("Title", text: $postTitle, axis: .vertical).lineLimit(2...3)
                TextField("Explain how it helps", text: $postBody, axis: .vertical).lineLimit(3...6)
                TextField("Estimated minutes", text: $suggestionMinutes)
                    .keyboardType(.numberPad)
                TextField(suggestionKind == "suggestedMeal" ? "Ingredients (one per line)" : suggestionKind == "workout" ? "Exercises (one per line)" : "Steps (one per line)",
                    text: $suggestionSteps, axis: .vertical).lineLimit(3...9)
                Text("Your suggestion will be shared with the same audience as the request.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var giftStep: some View {
        Group {
            Section("Thank a member") {
                Text(nudge.prompt)
                Picker("Tokens", selection: $giftCount) {
                    Text("1").tag(1)
                    Text("5").tag(5)
                    Text("10").tag(10)
                    Text("25").tag(25)
                }.pickerStyle(.segmented)
                TextField("Gift message", text: $giftMessage, axis: .vertical).lineLimit(2...5)
                Text("Gifts transfer tokens from your wallet; no tokens are created. Tap Confirm & send tokens to transfer.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
    private var canAdvance: Bool {
        guard draftViewer != nil, draftViewer == live.profile?.userId, !live.isPreviewMode else { return false }
        if nudge.kind == "goalRequest" {
            if stage == 0 { return goalTitle.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 }
            if stage == 1 { return true }
        }
        if nudge.kind == "gift" { return nudge.recipientId != nil && giftCount <= (live.profile?.tokens.balance ?? 0) && !giftMessage.trimmingCharacters(in: .whitespaces).isEmpty }
        let good = postTitle.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 && postBody.trimmingCharacters(in: .whitespacesAndNewlines).count >= 8
        if reviewingLinkedContent && (linkedAudience == nil || linkedAudience == .privateOnly) { return false }
        if nudge.kind == "suggestion" { return good && !suggestionSteps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (1...240).contains(Int(suggestionMinutes) ?? 0) }
        return good
    }
    private var primaryLabel: String {
        if nudge.kind == "goalRequest" {
            if stage == 0 { return "Save goal & continue" }
            if stage == 1 { return "Continue to request" }
            return "Publish request"
        }
        if nudge.kind == "tip" { return "Publish tip" }
        if nudge.kind == "suggestion" { return "Publish suggestion" }
        return "Confirm & send tokens"
    }
    @MainActor private func advance() async {
        guard !saving, canAdvance else { return }
        saving = true
        defer { saving = false }
        do {
            if nudge.kind == "goalRequest" {
                if stage == 0 {
                    let goal = try await live.createNudgeGoal(title: goalTitle, description: goalDescription, category: goalCategory, isPublic: goalAudience == .everyone)
                    goalId = goal.id
                    need = goalNeeds[0]
                    stage = 1
                    return
                }
                if stage == 1 {
                    postTitle = "Can anyone help me with \(need.lowercased())?"
                    postBody = "I'm working toward \(goalTitle). I'm looking for \(need.lowercased())."
                    stage = 2
                    return
                }
                try await live.publishNudgePost(type: "request", subject: postTitle, body: postBody,
                                               scope: GoaliathLiveStore.scope(audience), goalId: goalId, areaName: audience.requiresArea ? area.trimmingCharacters(in: .whitespacesAndNewlines) : nil)
            } else if nudge.kind == "tip" {
                try await live.publishNudgePost(type: "tip", subject: postTitle, body: postBody,
                                               scope: GoaliathLiveStore.scope(audience),
                                               sourcePostId: nudge.sourcePostId, areaName: nudge.areaName)
            } else if nudge.kind == "suggestion" {
                guard let source = nudge.sourcePostId else { return }
                let steps = suggestionSteps.components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                try await live.publishNudgeSuggestion(kind: suggestionKind, title: postTitle,
                    description: postBody, durationMinutes: Int(suggestionMinutes) ?? 15,
                    steps: steps, sourcePostId: source, scope: GoaliathLiveStore.scope(audience), areaName: nudge.areaName)
            } else if nudge.kind == "gift" {
                guard let recipient = nudge.recipientId else { return }
                try await live.sendGift(to: recipient, count: giftCount, note: giftMessage)
            }
            // An action already succeeded if completion tracking fails. Don't re-submit it.
            try? await live.updateNudge(nudge, state: "completed")
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}
