# Goaliath — Member Content Visibility + Private Media (V2)

## Install

These V2 ZIPs supersede both original Member Content Visibility ZIPs; they include the original audience and migration changes. Apply the backend patch on top of the Experience Designer / Media update **and** the Spotter Workout Sessions patch (migration 016). Apply the iOS patch to the Xcode project root (the folder containing `goaliath/` and the `.xcodeproj`). These are replacements for affected files only; merge with any newer local edits before copying. No new Swift file target membership or npm dependencies are required.

1. Back up your backend and database. Apply the backend ZIP.
2. Run `npm run migrate:app` (new `017_member_activity_visibility.sql`).
3. Run `npm run check` and `npm test`. Some existing tests inspect the sibling iOS project source (`../goaliath/goaliath/App/...`); keep that structure or run targeted tests with `node --test tests/member_visibility.test.js`.
4. Deploy to Render FIRST, then deploy the iOS app. The new private upload endpoint does not exist on older backends, so private uploads fail closed instead of using the old public route. The admin UI does not need a special rebuild beyond normal deployment.
5. Apply the iOS ZIP, build and test in Xcode. Roll out the backend and client together: old clients that submit private or missing post/suggestion scopes will receive HTTP 400 and must select a supported scope.

## Audience policy

| Creation | Initial selection | Choices |
|---|---|---|
| New request, tip, suggestion (including instant-search-to-request and goal-to-request) | Everyone | Everyone, City, Local Area, My Network |
| Standalone comment submitted to member posts API | Explicit selection required | Same four non-private scopes |
| New custom activity, meal, task, independent workout | Everyone | Same four choices + Private |
| Goal picker and new nudge-created goal | Everyone | Everyone, Private (existing goal schema stores `is_public` only) |
| Linked nudge tip or suggestion, replies and comments on existing items | Source audience | Confirm inherited scope for linked nudge contributions; do not broaden source |
| Messages, gifts, instant intent searches, personal copies of suggestions, Spotter bookings, workout execution/attendance, questionnaire answers | Private or existing recipient/authorization rules | No public audience picker |

My Network means accepted Goaliath connections. City and Local Area retain the existing profile-based geographical rules; they are not arbitrary radius searches or necessarily subsets of My Network. The minimum selectable social scope is My Network; there is no Private option. Everyone means all authenticated Goaliath members subject to blocking and existing policies, not anonymous web visitors. Public Storage files are a separate issue.

The composer shows a final Confirm Visibility sheet. The user can select a different audience, return to editing, or confirm. No content save or file upload occurs merely by opening the sheet. Goal selection has a final Everyone/Private confirmation. New content starts with Everyone, not the user's last selection.

## Backend enforcement

`memberSocialScope` rejects explicit `private`, missing, and invalid scope values on new member `POST /v1/posts`, `/v1/suggestions`, and typed suggestion records through `/v1/content`. Source-linked nudge suggestions inherit a non-private source scope and reject a conflicting selected scope. Linked post/suggestion reads additionally check the source audience; retaining the same scope label is not by itself sufficient because different authors can have different connections.

No database-wide default was flipped to public. Existing private content, historical schedules, admin-curated assignments, bookings, direct messages and profile discoverability are not republished. Admin APIs continue to support targeted distribution and existing private administrative content. Existing private posts/suggestions are not silently widened; this change governs new member creations.

## Shared activities

The prior schedule API stored scope, but member schedule entries were not surfaced to other members. Migration 017 adds `app.timeline.member_shared BOOLEAN NOT NULL DEFAULT false`. New custom activities created with an explicit `shareConfirmed: true` and non-private scope may appear as read-only activity cards in eligible members' feeds. A shared card includes the submitted title, notes, date/time, location and attachments; it does not expose actual workout session/attendance data. The owner retains normal schedule controls. Cancelled, skipped, deleted, suspended-owner and booked activities are excluded from the new shared activity feed query. Existing schedule rows remain unshared even if their old scope value was non-private. Realtime invalidation signals former and current audiences without including content.

`PATCH /v1/timeline/:id/visibility` with `{ "scope": "private" }` stops sharing an owned activity. My Schedule shows its sharing status and a Stop sharing action. This does not delete the schedule item or already-uploaded public files. Edits to a shared activity remain visible to its audience; the edit sheet displays a notice. The new feed is not a new public schedule endpoint, nor does it create public workout session logs.

## Media Storage — new in V2

| Selected content audience | Bucket for new member uploads | In-app visibility |
|---|---|---|
| Everyone | Public | All eligible Goaliath members |
| City | Public | Eligible members in the selected city |
| Local Area | Public | Eligible members in the selected area |
| My Network | Public | Accepted connections |
| Private | Private | Activity owner, or authorized recipients for messages |

Posts and suggestions remain non-private (My Network is the minimum selectable social audience). The audience review no longer requires Everyone for attachments. It shows the Storage behavior for the selected scope before uploading. Existing admin-curated media, Spotter trainer assets, profile pictures and questionnaire media retain their existing access rules. Member goals have no attachment UI. Bookings and personal copies of catalog suggestions do not accept newly uploaded custom attachments; create a custom activity to attach personal files.

### Render / Supabase configuration

Keep your existing environment variables. Confirm `MEDIA_PRIVATE_BUCKET` is the exact name of an existing private Supabase bucket, different from the public bucket. Both bucket names must be valid and match the actual visibility in Supabase. The backend accepts 3–63 characters (letters, digits, hyphens and underscores). Its existing URL validator expects an HTTPS `*.supabase.co` project URL. No credentials belong in iOS.

```env
SUPABASE_URL=https://YOUR_PROJECT.supabase.co
SUPABASE_SERVICE_ROLE_KEY=YOUR_EXISTING_SERVER_SIDE_KEY
MEDIA_PUBLIC_BUCKET=YOUR_EXISTING_PUBLIC_BUCKET
MEDIA_PRIVATE_BUCKET=YOUR_EXISTING_PRIVATE_BUCKET
MEDIA_PUBLIC_UPLOADS_ENABLED=true
```

Supabase must have a public bucket and a separate non-public bucket. Keep private-bucket policies from granting unrestricted anonymous access. Render must deploy the environment change, not just save it. The existing `/v1/admin/media/config` endpoint indicates whether settings pass validation, while uploads verify actual bucket visibility against Supabase. Do not enable public access on the private bucket. No extra npm package, Swift package or PostgreSQL migration beyond original migration 017 is required.

### API and data contract

- `POST /v1/media/upload`: legacy public route, now accepts `X-Content-Scope` (`everyone`, `myNetwork`, `localArea`, `city`) and `X-Media-Visibility: public`, with `X-Public-Media-Confirmed: true` for explicit audience uploads. Profile photo uploads retain the same public path.
- `POST /v1/media/upload/private`: dedicated authenticated member-private endpoint, requires `X-Content-Scope: private` and uses only the private bucket. The client selects the route before sending bytes. A stale public-only server returns 404 instead of storing private bytes publicly. Invalid settings, missing buckets or a visibility mismatch fail without uploading. No fallback to public.
- Both use `Content-Type: application/octet-stream`, `X-Media-Mime`, Better Auth bearer authorization, existing file signature and 16 MB limit. New scope-aware uploads reject GIFs. Response: `{ "url": "...", "kind": "image" | "video", "public": true | false }`. iOS checks the returned Storage mode.
- Member-private uploads use `member-uploads/<sha256(authenticated member ID)>/<uuid>.<ext>`. The stored HTTPS reference uses the Supabase `object/authenticated` path and contains no signed token. It is not publicly accessible. The API does not trust a user-supplied owner ID.
- New private custom activities and direct messages require member-owned private references for attachments. The backend normalizes signed references to stable references before persistence and checks the owner namespace and content scope. Private references are rejected in posts, suggestions, profile fields and other unsupported routes. Activity edits use the persisted scope. Existing public attachment URLs already on private activities may be retained on an edit, but not newly added as private attachments.
- Authorized record responses return signed URLs (one-hour lifetime). `POST /v1/media/resolve` with `{ "url": "<canonical or signed member-private reference>" }` renews access only if the requesting member owns the non-deleted private activity referencing the file or is a participant in the referencing message conversation. Possession of a URL or path alone is insufficient to renew it. The server signs only after checking access and returns `Cache-Control: private, no-store`.
- The member-facing schedule DTO now retains media arrays. My Schedule and pinned activity details render photos and videos. The member-private attachment viewer obtains fresh authorized URLs when displayed and offers retry/reload controls. The chat thread now stages local photos/videos and files, previews them, uploads privately on Send, and displays attachments. No new public confirmation prompt is added to direct messages. A failed upload does not send the message or publish content; draft attachments remain for retry. The composer tracks which Storage mode was used so a changed audience cannot reuse an upload from the wrong bucket.
- Existing authorized administrators retain the dashboard's established read permissions, including access to member activity records and support conversations. Private member attachments cannot be cloned to other members or republished by administrative assignment or other content editors. Admins can retain existing references on the same private activity during an edit; they cannot attach another member's private reference or switch it to a shared scope while retaining that private file. Shared activity cards defensively strip member-private references.

### Important boundaries

This is Storage access control, not end-to-end encryption. Public Storage links are accessible outside Goaliath regardless of the content audience. Signed private links can be used by anyone who obtains the link until it expires; a fresh link is authorized against the stored content record. Existing public files do not become private retroactively: Stop Sharing removes the activity from the feed but does not revoke its public file URLs. If a failed draft previously uploaded a file publicly and the user then chooses Private, it is uploaded anew into private Storage; the earlier public object is not silently deleted. Deleting an attachment or abandoning a draft does not automatically remove the Storage object. Review cleanup/retention separately rather than deleting shared media blindly. Existing legacy chat attachments remain unchanged; new chat attachments must be private uploads. Long videos remain subject to the existing 16 MB limit; GIFs remain disabled. Other screens that display a signed URL from a feed response get a fresh link when the underlying feed reloads; the dedicated activity and chat attachment viewers also request a fresh link and offer explicit retries. Live Supabase, PostgreSQL and physical-device validation are still required.

## Verification

- `npm run check`: passed.
- `npm test`: 158 passed, 0 failed, 1 skipped (existing live Socket.IO handshake test has no dependency available).
- Five new backend tests cover all five audience upload modes; private bucket failures; private-reference authorization and scope validation; real Express route handling with mocked Storage/database queries and signed link renewal; shared feed redaction and admin copy rejection.
- All 16 affected Swift source files passed Swift frontend syntax parsing. This is not a full Xcode build or iOS runtime test.
- No live Render environment or database changes were made, and no files were uploaded to the user's Supabase project during testing.

## Acceptance checklist (staging / two member accounts)

1. Apply migration 017 if it has not been applied already. Confirm Everyone is the default; posts and suggestions cannot select Private. Confirm the original goal selection, activity sharing and Stop Sharing workflows remain intact.
2. Create a request, tip or suggestion with a photo under My Network, Local Area and City. Confirm the selected audience is retained, the attachment goes to public Storage and no Everyone requirement appears.
3. Create a custom private activity with photo and video. Confirm the private bucket receives `member-uploads/` objects, the database stores `object/authenticated` references (no token), the owner sees the media in My Schedule and another account cannot renew the link. Attempt private attachment submission to a shared activity: expect 400.
4. Create a direct message with photo/video. Confirm only authorized participants can obtain new signed links. Verify a third account receives 404 from the resolve route even if it knows the URL. Confirm the draft stays intact after a failed upload.
5. Disable the private bucket configuration or make a staging bucket visibility mismatch. A private upload must fail; no public object or new content should be created. Never change your production private bucket to public for this test.
6. Verify all public audience confirmation paths, profile photo onboarding, Spotter recordings and administrative media uploads remain functional. Verify existing member-private activity attachments can be preserved in a private metadata edit but cannot be reassigned or republished.
7. Verify reopening private attachments obtains fresh signed links; test image and video playback on a real device. Confirm that stopping sharing of an old public activity produces the warning about already-public files.
