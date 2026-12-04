# Goaliath V5 — What's Next? (iOS patch)

Apply on top of Package 1 Production and Design Your Day V1–V4 iOS patches, in order. This patch is incremental. Merge if there are local changes since V4. The paired backend V5 patch and migration 023 must be deployed first.

Extract at the Xcode project root, not inside the nested app source folder. New files are under the synchronized Xcode App/Home folder; if your project uses explicit references, add them to the app target and add the new test file to goaliathTests. Clean build folder and build/run on a simulator or device.

## Changes
- `GoaliathActivityReadinessModels.swift`: Codable request/response models (the response is Decodable, actions Encodable). Dates use the existing GoaliathJSON fractional/standard ISO8601 decoder.
- `GoaliathActivityReadinessCard.swift`: dynamic confirm/preparation views, backend photos, existing next commitment summary, simple confirmation, shuffle/replace, snooze, skip, favorite, generic reserve-time and custom title. Preparing for a parent activity is explicitly optional. User can open the full V4 day planner from the calendar button, or use the existing right-side schedule button. No speculative client scheduling.
- `GoaliathLiveStore.swift`: session-scoped authenticated GET/POST, generation guards, write serialization, stable request IDs for ambiguous retry, and independent post-commit reconciliation. Readiness is reset on sign-out or sample preview. Failed reads remove the optional readiness card rather than block HomeView.
- `HomeView.swift`: no longer pins Design Your Day by local readiness flag. Refreshes readiness on entry, foreground, 30-second home timer, schedule change, planner dismissal, and realtime invalidation. Normal social rotation continues; selected recommendation stays stable unless changed/removed.
- `HomeOverLay.swift`, `BottomOverLay.swift`, `CardContentLayer.swift`: existing pinned execution activity remains first; readiness card takes the next fixed slot when present, using authorized activity photo or fallback icon. V4 planner and wheel remain accessible. No duplicated calendar card. Existing execution detail/Spotter flow is unchanged.
- `GoaliathActivityReadinessTests.swift`: decoder and action UUID tests.

## Verify
1. Open app with an empty schedule during daytime. One suggestion should appear, not a list. Confirm; verify actual saved activity, then see next relevant recommendation/preparation or social feed. No phantom commitment if card dismissed.
2. Another idea should change source; reserve-time should create only a generic title; favorite should influence future ranking. Later should snooze; skip should not keep resurfacing the same slot. Test custom title.
3. Set a future meal and workout. Check preparation actions including ready or adding a short private task. If no free gap, the scheduling action should not appear.
4. Confirm two main activities. When no preparation is due, readiness disappears and social feed rotates. Verify current activity first in bottom tiles and existing Spotter execution.
5. Tap calendar to open V4; confirm an entire day, and confirm readiness recalculates on returning. Existing right-side schedule button still works.
6. Test rapid taps, lost network response, retry, session changes, midnight, time zone change, offline/reconnect, stale card rejection, and multiple devices. Confirm no accidental public schedule sharing.

## Validation and scope
Eight modified/new Swift files (including the test file) passed syntax parsing; Foundation-only DTOs passed `swiftc -typecheck` and three standalone encode/decode assertions using the existing JSON codec. Full SwiftUI compilation, Xcode test suite and simulator/device verification remain required; Linux has no Apple iOS SDK. Backend recommendations use deterministic rules, not AI, and all new interactions are in-app (no push notifications or continuous background processing). V4 routine/favorite preferences are still local; V5 learns independently from server-side decisions and confirmed/recorded history. No automatic network requests or admin configuration screen. Preparation dependency records do not automatically delete previously confirmed tasks if the parent changes.
