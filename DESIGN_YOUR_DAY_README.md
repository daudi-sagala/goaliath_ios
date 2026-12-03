# Goaliath — Design Your Day (pre-launch patch)

Baseline: `goaliath_Package1_Production.zip` (December 2, 2026). Merge only the listed files into the project root (the directory containing `goaliath.xcodeproj`). If you changed these files locally after Package 1, merge rather than blindly overwrite. The Xcode project uses synchronized folders, so the new Swift files should enter the app and test targets automatically; verify target membership in Xcode.

## Files

New:
- `goaliath/App/Home/GoaliathDayPlanningPolicy.swift` — date, future-minute, review/skip, and per-member/per-date readiness policy.
- `goaliath/App/Home/GoaliathDesignYourDayCard.swift` — synthetic home card and CTA.
- `goaliath/App/Home/GoaliathDesignYourDayView.swift` — full-screen timeline, date picker, contextual suggestions, activity composer, and activity detail actions.
- `goaliathTests/GoaliathDayPlanningPolicyTests.swift` — Swift Testing policy coverage.

Updated: HomeView, HomeOverLay, BottomOverLay, CardContentLayer, GoaliathSavedTimelineView, GoaliathPinnedActivityDetailView, GoaliathLiveStore. No Xcode build configuration, authentication, Spotter session, media, or production environment files are replaced.

## Behavior

- First focus: earliest available unreviewed/unskipped hour from 05:00 onward. At 14:49:21 the 14:00 row is focused; the earliest minute is 14:50. Past dates are read-only. Activities that started before 05:00 are displayed in a separate section.
- Scroll anchor: a one-point marker at the hour row's beginning aligns to 40% of the scrollable viewport. Adjacent activities stack if they would overlap; each activity belongs to its start hour only. Ends can be later in the day or another date. Start time is revalidated when saving.
- Suggestions are meal, workout, work, walk and rest (meal title is time-dependent). A suggestion opens the editor with defaults. Custom titles also open the editor; type, minute and end date can be changed. These are personal schedule entries, not catalog bookings. Existing workout detail links to Spotter; live/partner bookings still require the existing Spotter booking flow.
- Hour planned and Skip hour advance to the next unresolved available hour, without completing/skipping a scheduled activity. The user explicitly confirms My day is ready; no mandatory meal/workout/work quotas. Closing early preserves progress. Reopen planning re-pins the current day. Future-day readiness does not unpin today's card.
- First tile is the planner until readiness is marked or no future minute remains. Existing active/upcoming activity gets the second tile while planning is due; it returns to the first afterward. Only discovery tiles slide. The planner stays accessible in the rotating pool and via My Schedule > Design Your Day.
- Schedule records use the existing authenticated `POST /v1/timeline` with scope `private`, shareConfirmed false, and no media. Selected-date read uses `GET /v1/timeline?from=...&to=...` (existing 100-row/day limit); realtime notifications and returning to the foreground trigger reloads. No fake activities are written, and debug preview does not expose the planner. Day-readiness metadata is stored only on the current device using UserDefaults scoped by member and local civil date. Schedule entries are authoritative backend records. Readiness is not cross-device, and is not an execution/achievement status.
- The original backend bootstrap returned the earliest 100 schedule records; apply the companion backend patch to keep active/upcoming activities in its bounded response. No schema migration. Old historical overview remains limited by the bootstrap snapshot; date-specific planner queries are independent of it.
- Existing API does not guarantee idempotency for timeline creation after a lost network response. The editor prevents double taps, disables resubmission after an uncertain failure and requires closing/refreshing before retry. Do not retry if the item already appears. A future backend idempotency change would provide stronger guarantees.

## Apply and verify

1. Make a git commit/backup. Unzip this patch into the iOS project root. Merge any local edits to the existing files. Open `goaliath.xcodeproj`, clean/build, then run the tests (Product > Test).
2. Apply the separate backend patch at the Package 1 backend root, run `npm ci`, `npm run check`, `node --test tests/integrated_server.test.js`, and deploy to staging first. No migration is required. Check the selected backend URL from your Package 1 configuration.
3. Sign in with a real test account; ensure the planner occupies tile 1. Verify feed rotation and arrows keep tile 1 stable and that an existing due activity occupies tile 2.
4. Launch after 05:00 and verify past minutes cannot be chosen. Select tomorrow, choose 11 AM, add Lunch at 11:30 AM ending 12:30 PM; it must appear only in the 11 AM row. Try a work activity spanning multiple hours. Add a custom title; change kind. Confirm records appear in My Schedule and survive app relaunch. Confirm private entries are not shared in discovery.
5. Review and skip hours; exit and return. Verify the next unresolved future hour is selected, and the pin remains. Confirm My day is ready; the planner unpins immediately, and active activity returns to slot 1. Verify reopening via My Schedule, re-pinning, next-day reset, and account isolation. Test with no network, retry after connection recovery, and check not to duplicate after an ambiguous save. Test on a smaller phone and with Dynamic Type/VoiceOver.
6. In staging, test a user with >100 historic activities and one current/upcoming entry; bootstrap must include the upcoming entry, and the date-filtered planner must still load the chosen day. Check app launch and Spotter and social card regression tests.

## Validation performed here

- Swift parser passed for modified/new files, including the new test source. Foundation-only standalone harness compiled and passed 15 policy assertions (hour boundaries, late launch, skip/review, account/day persistence, and DST dates).
- No Xcode/iOS SDK or simulator in the Linux environment, so SwiftUI type-check/build, layout, device behavior, and Xcode tests are NOT verified. No staging database or deployed API was accessed. Backend Node syntax checks passed; integration test could not start because the production source archive contains no installed dependencies (`express` missing). Run the checks above before merging/releasing.
- Network founder/incentive features deliberately not implemented.
