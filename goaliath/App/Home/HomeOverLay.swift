import SwiftUI

/// Restores your ORIGINAL BottomOverLay (the one in your existing project).
/// The activity is represented by a temporary CardData in slot zero; the
/// original BottomOverLay still owns EVERY tile's size, shape and layout.
/// No extra bar, "Discover" label, page counter or empty discovery tile is added.
struct HomeOverLay: View {
    var geometry: GeometryProxy
    @Binding var showMenu: Bool
    @Binding var showGoals: Bool
    var cardData: [CardData]
    @Binding var selectedCard: CardData

    // Retained for source compatibility with existing HomeView/BottomOverLay.
    let currentPage: Int
    let pageCount: Int
    let slideDirection: TileSlideDirection
    let onPrevious: () -> Void
    let onNext: () -> Void

    // Pinned activity support supplied by the current HomeView.
    var pinnedActivity: GoaliathScheduleActivity? = nil
    var plannerPinned = false
    var plannerDay = Date()
    var now: Date = Date()
    var onPinnedTap: ((GoaliathScheduleActivity) -> Void)? = nil
    var onOpenPlanner: ((Date) -> Void)? = nil
    /// Fired on an actual user tap, not on automatic selection or feed refresh.
    var onDiscoverySelect: ((CardData) -> Void)? = nil
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var showSchedule = false
    @State private var openPlannerAfterSchedule: Date?

    private var cardsForBottomRow: [CardData] {
        var fixed: [CardData] = []
        if let pinnedActivity { fixed.append(GoaliathPinnedCardAdapter.makeCard(from: pinnedActivity, at: now)) }
        if plannerPinned, let prompt = live.readiness?.card { fixed.append(prompt.card) }
        let ids = Set(fixed.map(\.cardDataId))
        let others = cardData.filter { card in
            guard !ids.contains(card.cardDataId) else { return false }
            if let pinnedActivity {
                return card.cardDataId != pinnedActivity.id && card.cardDataType.activity?.activityId != pinnedActivity.id
            }
            return true
        }
        return fixed + Array(others.prefix(5 - fixed.count))
    }

    /// Tapping the synthetic first card opens the real pinned-activity sheet,
    /// without changing selectedCard or showing the synthetic card in the feed.
    private var interceptedSelection: Binding<CardData> {
        Binding(
            get: { selectedCard },
            set: { incoming in
                if let pinnedActivity,
                   incoming.cardDataId == GoaliathPinnedCardAdapter.cardID(for: pinnedActivity) {
                    onPinnedTap?(pinnedActivity)
                } else {
                    selectedCard = incoming
                    onDiscoverySelect?(incoming)
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            TopOverlay(
                geometry: geometry,
                showMenu: $showMenu,
            )
            Spacer(minLength: 0)
            VerticalRightOverlay(
                firstName: live.profile?.firstName,
                onOpenSchedule: { showSchedule=true },
                onPublishTimeline: { try await live.publish($0) }
            )

            // IMPORTANT: Reuse the original, compact five-tile component.
            // Do not add GoaliathPinnedBottomBar or wrap it in a taller card.
            BottomOverLay(
                cardData: cardsForBottomRow,
                selectedCard: interceptedSelection,
                currentPage: currentPage,
                pageCount: pageCount,
                slideDirection: slideDirection,
                fixedCount: (plannerPinned ? 1 : 0) + (pinnedActivity == nil ? 0 : 1),
                plannerDay: plannerDay,
                onPrevious: onPrevious,
                onNext: onNext
            )
        }
        .sheet(isPresented: $showSchedule, onDismiss: {
            if let date = openPlannerAfterSchedule { openPlannerAfterSchedule = nil; onOpenPlanner?(date) }
        }) {
            GoaliathSavedTimelineView(activities: live.schedule, onSetStatus: { item,status in
                _Concurrency.Task { @MainActor in
                    do { try await live.setActivityStatus(item, to: status) }
                    catch { live.errorMessage = error.localizedDescription }
                }
            }, onEditActivity: { item, title, details, starts, ends, location in
                _Concurrency.Task { @MainActor in
                    do { try await live.editActivity(id: item.id, title: title, details: details,
                        startsAt: starts, endsAt: ends, location: location) }
                    catch { live.errorMessage = error.localizedDescription }
                }
            }, onStopSharing: { activity in
                try await live.stopSharingActivity(id: activity.id)
            }, onOpenPlanner: live.isPreviewMode || onOpenPlanner == nil ? nil : {
                date in openPlannerAfterSchedule = date; showSchedule = false
            })
        }
    }
}
