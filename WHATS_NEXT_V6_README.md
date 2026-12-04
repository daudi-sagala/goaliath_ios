# Goaliath V6 — What's Next only

Baseline: Package 1 plus V1–V5 and migration compatibility fix. Apply over your current V5 project; merge local changes rather than overwrite them. Back up or commit first. This is a feature patch, not a full Package 1 refresh.

1. Extract the ZIP into the project root, preserving paths.
2. Run `sh remove_retired_day_planner.sh` from that root. This explicitly removes the old source/test files and superseded planner/readiness README files. It never deletes schedule records, database migrations, .env, credentials or unrelated files. The guard checks the V6 source first. If any deleted file has your own changes, review before running.
3. Clean Build Folder in Xcode, then build and run. The Xcode synchronized groups in the baseline automatically discover changes; remove stale references manually if your local project uses explicit groups.

My Schedule has an Add Activity button for today/future days, opening the existing composer with the selected day and private default. The calendar button on What's Next opens My Schedule. The fallback card provides direct manual creation and retry when the endpoint fails; DEBUG shows HTTP status/error. Ordinary social rotation is preserved, urgent owner response/expiry cards win automatic selection, manual selection is respected. No fabricated suggestions.

Test: empty schedule at 23:26, choose next meal tomorrow, confirm, verify next candidate, confirm second, verify no discretionary prompt. Test My Schedule -> Add Activity with meal/workout/task/other and chosen future date. Test 404/500 and retry. Run Xcode unit tests.

Swift syntax parsed, but no iOS SDK here; full Xcode compile and device verification outstanding.
