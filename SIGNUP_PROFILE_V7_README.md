# Required signup profile — V7 iOS patch

Baseline: Package 1 original iOS archive with V1–V6 patches applied and the corrected HomeView.swift. This patch changes only signup/profile and the live store; it does not replace HomeView or restore Design Your Day.

1. Deploy the corresponding backend patch to staging first. Confirm /v1/profile exposes signupProfileComplete and cityKey. Old servers lack the required completion flag, so the updated app intentionally does not bypass the gate.
2. Back up/commit the current project. Extract into the Xcode project root, merging any newer local modifications to GoaliathLiveStore.swift (especially V6 readiness updates).
3. Ensure new GoaliathSignupProfileModels.swift and GoaliathSignupProfileTests.swift are in their appropriate synchronized Xcode target folders. Clean Build Folder and build/test.

The shared MainView gate checks server-confirmed signupProfileComplete on every verified session, regardless of authentication provider. Email signup is followed by the required profile setup form. Apple/Google sign-in buttons are still disabled in the current source and are not enabled by this patch. When real provider authentication is implemented, use the existing verified-session path; do not route directly to HomeView. Existing members missing a confirmed photo/avatar or city will be asked to finish once. Existing confirmed photo/avatar or city can be retained. No Maybe Later action; an avatar is an explicit alternative to an uploaded photo. Sign-out is available.

Use a city, optional state/region, and country selected from a searchable ISO list. The app does not request GPS permission. Profile photos use the existing public image bucket; the form discloses public links. City may be visible with profile/contributions. Neither signup nor city collection automatically opts members into discovery.

Test: email signup with new account, invalid/empty fields, photo and avatar cases, denied/failed photo load, backend error and retry, app relaunch before/after completion, sign-out mid-onboarding, existing members missing one field, completed existing member, V6 What's Next? and My Schedule. After provider integration, repeat with real Apple and Google accounts. No Xcode/iOS SDK available here: syntax checks and Foundation-only model assertions are not an iOS build.
