import SwiftUI
import Foundation

struct GoaliathGoalPrompt: Identifiable {
    let id: String
    let title: String
    let category: UserGoalCategory
    let icon: String
    let tint: String
    let radius: CGFloat

    static let catalog: [Self] = [
        .init(id: "fitness", title: "Get Fit", category: .health, icon: "figure.run", tint: "237C59", radius: 30),
        .init(id: "income", title: "Make More Money", category: .financial, icon: "dollarsign.circle.fill", tint: "A16B21", radius: 16),
        .init(id: "weight", title: "Lose Weight", category: .health, icon: "heart.fill", tint: "B65B49", radius: 18),
        .init(id: "job", title: "Find a Job", category: .career, icon: "briefcase.fill", tint: "3676A1", radius: 30),
        .init(id: "language", title: "Learn a Language", category: .learning, icon: "character.book.closed.fill", tint: "6556A5", radius: 26),
        .init(id: "friends", title: "Make New Friends", category: .social, icon: "person.2.fill", tint: "A24F86", radius: 18),
        .init(id: "save", title: "Save Money", category: .financial, icon: "banknote.fill", tint: "438477", radius: 28),
        .init(id: "business", title: "Start a Business", category: .career, icon: "lightbulb.fill", tint: "A16B21", radius: 20),
        .init(id: "read", title: "Read More", category: .learning, icon: "book.fill", tint: "546CA9", radius: 18),
        .init(id: "sleep", title: "Sleep Better", category: .health, icon: "moon.stars.fill", tint: "6556A5", radius: 32),
        .init(id: "travel", title: "Travel More", category: .personal, icon: "airplane", tint: "387B91", radius: 25),
        .init(id: "mindfulness", title: "Practice Mindfulness", category: .personal, icon: "leaf.fill", tint: "39816A", radius: 17),
        .init(id: "confidence", title: "Build Confidence", category: .personal, icon: "star.fill", tint: "A24F86", radius: 28),
        .init(id: "volunteer", title: "Volunteer More", category: .social, icon: "hands.sparkles.fill", tint: "B65B49", radius: 20),
        .init(id: "skill", title: "Learn a New Skill", category: .learning, icon: "graduationcap.fill", tint: "546CA9", radius: 26),
        .init(id: "career", title: "Advance My Career", category: .career, icon: "chart.line.uptrend.xyaxis", tint: "3676A1", radius: 16),
    ]
}

struct GoaliathGoalCatalogEntry: Decodable {
    let id: String
    let title: String
    let category: UserGoalCategory
    let memberCount: Int
}
struct GoaliathGoalCatalogResponse: Decodable { let goals: [GoaliathGoalCatalogEntry] }

/// Existing full-screen goal picker. The same content also renders inline in Home.
struct PickGoalsView: View {
    var geometry: GeometryProxy
    @Binding var showGoals: Bool
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var saving = false
    var body: some View {
        NavigationStack {
            ScrollView {
                GoaliathGoalPickerContent(onSavingChanged: { saving = $0 })
                    .padding(20)
                    .frame(maxWidth: 650)
                    .frame(maxWidth: .infinity)
            }
            .background(Color(hex: "EDF6F9").ignoresSafeArea())
            .navigationTitle("Add Goals")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { showGoals = false }.disabled(saving)
                }
            }
        }
        .interactiveDismissDisabled(saving)
    }
}

/// Shared layout: no nested ScrollView when used in CardContentLayer.
struct GoaliathGoalPickerContent: View {
    var isCard = false
    var onFinished: (() -> Void)? = nil
    var onSavingChanged: ((Bool) -> Void)? = nil
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedIDs: Set<String> = []
    @State private var draft = ""
    @State private var customCategory: UserGoalCategory = .personal
    @State private var sharePublicly = true
    @State private var confirmGoalVisibility = false
    @State private var confirmationViewer: String?
    @State private var counts: [String: Int] = [:]
    @State private var countsUnavailable = false
    @State private var countsRequestID = UUID()
    @State private var saving = false
    @State private var errorText: String?
    @State private var successText: String?
    @State private var showMine = false
    private let navy = Color(hex: "263B55")
    private let muted = Color(hex: "637D91")
    private let accent = Color(hex: "526FA5")
    private var activeGoals: [UserGoal] { live.profile?.activeGoals ?? [] }
    private var cleanedDraft: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var remaining: Int { max(0, 3 - activeGoals.count) }
    private var full: Bool { remaining == 0 }
    private var chosen: [GoaliathGoalPrompt] { GoaliathGoalPrompt.catalog.filter { selectedIDs.contains($0.id) } }
    private var hasCustom: Bool { !cleanedDraft.isEmpty }
    private var selectionCount: Int { chosen.count + (hasCustom ? 1 : 0) }
    private func sameGoal(_ title: String, _ category: UserGoalCategory, _ other: String, _ otherCategory: UserGoalCategory) -> Bool {
        category == otherCategory && title.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(other) == .orderedSame
    }
    private func alreadyAdded(_ title: String, _ category: UserGoalCategory) -> Bool {
        activeGoals.contains { sameGoal(title, category, $0.title, $0.category) }
    }
    private var duplicate: Bool {
        chosen.contains { alreadyAdded($0.title, $0.category) } || (hasCustom &&
            (alreadyAdded(cleanedDraft, customCategory) || chosen.contains { sameGoal(cleanedDraft, customCategory, $0.title, $0.category) }))
    }
    private var canSave: Bool {
        !saving && !live.isPreviewMode && live.profile != nil && selectionCount > 0 && selectionCount <= remaining && !duplicate &&
        (!hasCustom || (3...160).contains(cleanedDraft.utf16.count))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !isCard {
                Picker("Goals", selection: $showMine) {
                    Text("Explore").tag(false)
                    Text("My Goals (\(activeGoals.count))").tag(true)
                }.pickerStyle(.segmented)
            }
            if showMine { myGoals } else {
                if full {
                    Label("You have 3 active goals. You can add another when an active goal ends.", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(muted)
                }
                goalGrid
                composer
            }
            if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
            if let successText { Label(successText, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green) }
            if isCard {
                Button("Not now") { onFinished?() }
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(muted).frame(maxWidth: .infinity).disabled(saving)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("Who can see these goals?", isPresented: $confirmGoalVisibility, titleVisibility: .visible) {
            Button(sharePublicly ? "Confirm Everyone (selected)" : "Share with Everyone") {
                sharePublicly = true; _Concurrency.Task { await save() }
            }
            Button(!sharePublicly ? "Confirm Private (selected)" : "Keep Private") {
                sharePublicly = false; _Concurrency.Task { await save() }
            }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Everyone is the default. You can keep goals private instead. Public active goals can connect you to other members if both enable goal networking. This choice applies to every selected goal.") }
        .task(id: live.profile?.userId) {
            counts = [:]
            countsUnavailable = false
            guard !live.isPreviewMode, live.profile != nil else { return }
            // Public totals are refreshed while visible; no private socket fan-out.
            while !(_Concurrency.Task.isCancelled) {
                if scenePhase == .active { await loadCounts() }
                do { try await _Concurrency.Task.sleep(for: .seconds(30)) } catch { return }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 5) {
            if isCard {
                Label("GOALS & RESOLUTIONS", systemImage: "target")
                    .font(.caption.weight(.bold)).foregroundStyle(accent)
            }
            Text("What do you want to achieve?")
                .font(.system(size: 27, weight: .bold, design: .rounded)).foregroundStyle(navy)
                .fixedSize(horizontal: false, vertical: true)
            Text("Select the goals that matter to you. Discover others working toward them.")
                .font(.system(size: 15, design: .rounded)).foregroundStyle(muted)
            Text("\(activeGoals.count) of 3 active goals · \(selectionCount) selected · \(remaining) available")
                .font(.caption.weight(.semibold)).foregroundStyle(accent)
        }
    }

    private var goalGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            GoalPromptFlowLayout(spacing: 10, rowSpacing: 12) {
                ForEach(GoaliathGoalPrompt.catalog) { goal in
                    goalTile(goal)
                }
            }
            Text(countsUnavailable ? "Member counts currently unavailable." : "Counts include members who have publicly shared each goal.")
                .font(.caption2).foregroundStyle(muted)
        }
    }

    private func goalTile(_ goal: GoaliathGoalPrompt) -> some View {
        let selected = selectedIDs.contains(goal.id)
        let added = alreadyAdded(goal.title, goal.category)
        let tint = Color(hex: goal.tint)
        return VStack(alignment: .trailing, spacing: 5) {
            Button {
                if selected { selectedIDs.remove(goal.id) }
                else if !added && selectionCount < remaining { selectedIDs.insert(goal.id) }
                successText = nil; errorText = nil
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: (added || selected) ? "checkmark.circle.fill" : goal.icon)
                        .font(.system(size: 15, weight: .semibold))
                    Text(goal.title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(selected ? Color.white : tint)
                .padding(.horizontal, 10).padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 61)
                .background(selected ? navy : tint.opacity(0.12), in: RoundedRectangle(cornerRadius: goal.radius))
                .overlay { RoundedRectangle(cornerRadius: goal.radius).strokeBorder(selected ? accent : tint.opacity(0.15), lineWidth: selected ? 2 : 1) }
            }
            .buttonStyle(.plain)
            .disabled(saving || (!selected && (added || selectionCount >= remaining)))
            .accessibilityAddTraits(selected ? [.isSelected] : [])
            .accessibilityHint(added ? "Already added" : (selected ? "Deselect this goal" : "Select this goal"))
            HStack(spacing: 4) {
                Image(systemName: "person.2.fill")
                if let count = counts[goal.id] {
                    Text("\(count.formatted(.number.notation(.compactName))) members")
                } else { Text("— members") }
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(muted).padding(.trailing, 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(counts[goal.id].map { "\($0) members have publicly shared \(goal.title)" } ?? "Member count unavailable")
        }
        .frame(minWidth: 112)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "pencil").foregroundStyle(accent)
                TextField("Add your own goal (optional)", text: $draft, axis: .vertical)
                    .lineLimit(1...3)
                    .onChange(of: draft) { _ in successText = nil; errorText = nil }
                if hasCustom { Button { draft = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Clear custom goal") }
            }
            .padding(12).background(.white, in: RoundedRectangle(cornerRadius: 20))
            .disabled(saving || (!hasCustom && selectionCount >= remaining))
            if hasCustom {
                Picker("Category", selection: $customCategory) {
                    ForEach(UserGoalCategory.allCases, id: \.self) { Text($0.title).tag($0) }
                }.disabled(saving)
            }
            if selectionCount > 0 {
                Toggle("Share selected goals publicly", isOn: $sharePublicly)
                    .font(.subheadline).tint(accent).disabled(saving)
                Text("Everyone is selected by default. Private goals are never used for shared-goal networking. The choice applies to every goal in this selection.")
                    .font(.caption).foregroundStyle(muted)
                if duplicate { Text("Remove goals that are already active or repeated in your selection.").font(.caption).foregroundStyle(.red) }
                if selectionCount > remaining { Text("Your available slots changed. Deselect a goal to continue.").font(.caption).foregroundStyle(.red) }
            }
            Button {
                confirmationViewer = live.profile?.userId
                confirmGoalVisibility = true
            } label: {
                HStack {
                    if saving { ProgressView().tint(.white) }
                    Text(saving ? "Adding…" : (selectionCount > 1 ? "Add \(selectionCount) Goals" : "Add Goal"))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }.frame(maxWidth: .infinity).padding(13)
            }
            .buttonStyle(.borderedProminent).tint(accent)
            .disabled(!canSave)
            if live.isPreviewMode { Text("Preview only — sign in to save goals.").font(.caption).foregroundStyle(muted) }
        }
    }

    private var myGoals: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let goals = live.profile?.goals, !goals.isEmpty {
                ForEach(goals) { goal in
                    HStack(spacing: 12) {
                        Image(systemName: goal.category.symbol).foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(goal.title).font(.headline).foregroundStyle(navy)
                            Text("\(goal.category.title) · \(goal.status.rawValue.capitalized)").font(.caption).foregroundStyle(muted)
                        }
                        Spacer()
                        Image(systemName: goal.isPublic ? "globe" : "lock.fill").foregroundStyle(muted)
                    }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white, in: RoundedRectangle(cornerRadius: 17))
                }
            } else { Text("No goals yet. Explore and add your first goal.").foregroundStyle(muted) }
        }
    }

    @MainActor private func loadCounts() async {
        let user = live.profile?.userId
        let requestID = UUID()
        countsRequestID = requestID
        do {
            let result = try await live.goalCatalog()
            guard !(_Concurrency.Task.isCancelled), user == live.profile?.userId, countsRequestID == requestID else { return }
            counts = Dictionary(result.map { ($0.id, $0.memberCount) }, uniquingKeysWith: { first, _ in first })
            countsUnavailable = false
        } catch {
            guard !(_Concurrency.Task.isCancelled), user == live.profile?.userId, countsRequestID == requestID else { return }
            countsUnavailable = true
        }
    }

    @MainActor private func save() async {
        guard canSave, let confirmationViewer, confirmationViewer == live.profile?.userId else { return }
        var input = chosen.map { GoaliathGoalSelection(title: $0.title, category: $0.category, isPublic: sharePublicly) }
        if hasCustom { input.append(.init(title: cleanedDraft, category: customCategory, isPublic: sharePublicly)) }
        saving = true; onSavingChanged?(true); errorText = nil; successText = nil
        defer { saving = false; onSavingChanged?(false) }
        do {
            let goals = try await live.addPickerGoals(input)
            selectedIDs.removeAll(); draft = ""; sharePublicly = true
            successText = goals.count == 1 ? "Added \(goals[0].title)" : "Added \(goals.count) goals"
            if isCard { onFinished?() } else { await loadCounts() }
        } catch { errorText = error.localizedDescription }
    }

}

// Reused from the previous AddToTimelineSheet: natural widths, justified rows.
private struct GoalPromptFlowLayout: Layout {
    var spacing: CGFloat = 10
    var rowSpacing: CGFloat = 8

    private func frames(
        width proposedWidth: CGFloat,
        subviews: Subviews
    ) -> (size: CGSize, rects: [CGRect]) {
        let available = proposedWidth.isFinite ? max(1, proposedWidth) : 350
        guard !subviews.isEmpty else {
            return (CGSize(width: available, height: 0), [])
        }

        // Measure natural tile widths first, so rows still have an organic mix.
        let widths = subviews.map {
            min(available, max(1, $0.sizeThatFits(.unspecified).width))
        }
        var rows: [[Int]] = []
        var current: [Int] = []
        var naturalRowWidth: CGFloat = 0

        for index in subviews.indices {
            let nextWidth = widths[index] + (current.isEmpty ? 0 : spacing)
            if !current.isEmpty && naturalRowWidth + nextWidth > available {
                rows.append(current)
                current = []
                naturalRowWidth = 0
            }
            current.append(index)
            naturalRowWidth += widths[index] + (current.count == 1 ? 0 : spacing)
        }
        if !current.isEmpty { rows.append(current) }

        // Avoid an isolated final tile when the prior row has three or more.
        if rows.count >= 2 && rows[rows.count - 1].count == 1
            && rows[rows.count - 2].count >= 3 {
            let candidate = rows[rows.count - 2].last!
            let final = rows[rows.count - 1][0]
            if widths[candidate] + widths[final] + spacing <= available {
                rows[rows.count - 2].removeLast()
                rows[rows.count - 1].insert(candidate, at: 0)
            }
        }

        var result = Array(repeating: CGRect.zero, count: subviews.count)
        var y: CGFloat = 0

        for row in rows {
            let gapWidth = CGFloat(max(0, row.count - 1)) * spacing
            let natural = row.reduce(CGFloat.zero) { $0 + widths[$1] }
            let bonus = max(0, available - gapWidth - natural) / CGFloat(row.count)
            var x: CGFloat = 0
            var rowHeight: CGFloat = 0

            for (position, index) in row.enumerated() {
                // Assign the final tile the exact remaining width, avoiding
                // visible one-pixel gaps from floating-point rounding.
                let tileWidth = position == row.count - 1
                    ? max(1, available - x)
                    : widths[index] + bonus
                let tileSize = subviews[index].sizeThatFits(
                    ProposedViewSize(width: tileWidth, height: nil)
                )
                result[index] = CGRect(x: x, y: y, width: tileWidth, height: tileSize.height)
                rowHeight = max(rowHeight, tileSize.height)
                x += tileWidth + spacing
            }
            y += rowHeight + rowSpacing
        }

        return (CGSize(width: available, height: max(0, y - rowSpacing)), result)
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        frames(width: proposal.width ?? 350, subviews: subviews).size
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let positions = frames(width: bounds.width, subviews: subviews).rects
        for index in subviews.indices {
            let rect = positions[index]
            subviews[index].place(
                at: CGPoint(x: bounds.minX + rect.minX, y: bounds.minY + rect.minY),
                proposal: ProposedViewSize(width: rect.width, height: rect.height)
            )
        }
    }
}

