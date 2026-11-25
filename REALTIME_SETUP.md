# Goaliath real-time synchronization — implementation and rollout

## Deploy order

1. Back up your Render Postgres database. Keep your original ZIPs. The delivered backend does NOT contain your `.env` or `node_modules`; retain your existing private local `.env` and Render environment variables. Do not upload secrets to Git.
2. Extract both archives alongside one another (`goaliath_backend/` and `goaliath/`). The backend's existing cross-project tests assume this layout.
3. From the backend directory, with Node 22 and internet access:

```bash
npm install
npm run check
npm test
node --env-file=.env scripts/migrate.js
npm run build:admin
node --env-file=.env src/server.js
```

**Important dependency step:** `socket.io@4.8.1` is declared in package.json. The included package-lock.json is still the original lock: network DNS blocked npm registry access in the implementation environment. `npm install` MUST run first; it generates the matching lock. Commit both package.json and the regenerated package-lock.json before deploying to Render; afterwards use `npm ci` as usual. `npm run setup:realtime` is an alternative explicit installer. The existing Dockerfile uses `npm ci`, so it also requires the regenerated lock.

Run migration 013 on the database used by Render before deploying the updated server. If local and Render point to different databases, migrate each intentionally. Do not run `migrate-auth.js` again just for this feature. `/ready/realtime` should return HTTP 200 with `status: ok`, `listener: true`, `migrated: true`. `/ready` and `/ready/app` retain existing behavior. Deploy the updated backend (including migrations, source, package and lock) before the updated iOS app. No new paid service or Redis is required for this version. `REALTIME_ENABLED=false` disables the socket server for emergency rollback; REST remains available, and iOS has a 30-second foreground reconciliation fallback.

4. Open `goaliath/goaliath.xcodeproj` in Xcode. The SocketIO Swift package has been added to the app target (minimum 16.1.1, next-major upper bound). Choose File > Packages > Resolve Package Versions, then Product > Clean Build Folder and build. The existing Better Auth base URL is unchanged. Ensure the base URL is the same deployed backend and use HTTPS in production. There is no additional iOS token or API secret to configure.

## What was implemented

- Socket.IO attaches to the existing Node HTTP server. Uses WebSocket-only transport, namespace authentication from Better Auth bearer token, no client-supplied user ID; rejects suspended members. Each session is revalidated before targeted delivery, on sync ACK, and periodically. Logout tears down the iOS socket and invalidates its callbacks. The backend listener uses one PostgreSQL pool connection per instance.
- Migration `013_realtime.sql` adds commit-aware PostgreSQL `NOTIFY` triggers to existing application and matching tables, without altering existing records or auth schema. Targets owners, conversation members, gift parties, assigned form recipients, scoped post/content audiences, and Spotter participants. Notifications contain only internal recipient ID and domain, not user content; socket events contain only domain names. Old/new records notify previous audiences when content changes scope. Existing admin REST operations, jobs and direct database mutations produce the same hints. All REST authorization remains authoritative. Some indirect visibility changes (e.g. profile/connection changes affecting other viewers or an unexposed candidate) are repaired by periodic snapshots rather than instant delivery.
- Backend protocol: `goaliath:ready` (version 1), `goaliath:changed` (version + domain array), `goaliath:sync:request` (acknowledged session check). Domains: app, chat, posts, discovery, spotter, spotterChat. No application writes travel over sockets in this release. Existing REST mutations remain the only write path, preserving current validation/idempotency and media uploads.
- `GoaliathSocketManager.swift` is owned by the existing root `GoaliathLiveStore`. Root lifecycle starts on verified sign-in/foreground, stops on background/logout, reconnects, and reconciles at ready and every 30 seconds. `GoaliathLiveStore` serializes refreshes and coalesces changes while reads are in flight. Full bootstrap + nudges currently used for main app state; Spotter-only events refresh the appropriate screens. Account generation and pinned bearer credentials prevent late snapshots from being applied to a new account. HomeView observes updates and retains the selected card where possible. Existing 30s card rotation is presentation only. Chat store follows published conversations; open message and post-reply screens reload. Spotter live chat refreshes on a socket hint and keeps the old 5s fallback. LiveKit is unchanged.
- PostgreSQL LISTEN/NOTIFY is shared across instances connected to the same database, so admin and cross-instance publications do not require Redis. It is NOT a persistent event log: missed notifications are repaired by fresh snapshots, not replayed. Full snapshots are chosen as a first implementation to avoid incompatible model rewrites and ACK/revision races; server reads do not constitute one atomic snapshot across all domains. No durable offline mutation queue, generalized exactly-once commands, APNs, client optimistic updates, or admin-web inbound live UI refresh is included. Existing REST gift and Spotter idempotency behavior remains unchanged. A new durable mutation protocol and per-domain delta/replay can be added after deployment validation. Public-content fanout and per-delivery auth checks need benchmarking as membership grows.

## Validation performed

- Node syntax checks: passed.
- Existing backend tests + four new bridge/auth/coverage tests: 115 passed when extracted as siblings, using the uploaded original dependencies. A new real transport test is skipped until the Socket.IO package is installed (then `npm test` should exercise it).
- Swift syntax parsing (`swiftc -frontend -parse`) and Xcode project plist validation: passed. This is not an iOS build or SDK type check.
- NOT verified: real PostgreSQL migration execution, actual Socket.IO handshake with installed dependency, Xcode SwiftPM resolution/compilation, two-device/Render deployment, latency/load. This sandbox has no PostgreSQL server, Apple SDK or network access to npm. Run the below before production.

## Live acceptance checklist

Use staging accounts A and B, and two devices/simulators. Keep both on HomeView; use the admin UI as a third actor.

- [ ] Run migration and verify `/ready/realtime` returns HTTP 200. Confirm socket connection state does not display the reconnect banner. Run `npm test` after installing dependencies (transport test should no longer skip).
- [ ] A sends B a message; B's Home card, chat list and open thread update without tapping refresh. Confirm A's own message appears once.
- [ ] B responds to A's request; A's owner card and open reply history update. Confirm opening an owner response still acknowledges it and does not abruptly close the card.
- [ ] Admin creates a suggestion, assigns/excludes a member, edits/ends a post, grants tokens, assigns a form; affected accounts update. Unrelated accounts cannot fetch restricted data. Check gift balance and recent transactions for both parties.
- [ ] Schedule/create/start/complete/cancel an activity, including from admin; HomeView pin and saved timeline reconcile. Create/update a goal and check nudges.
- [ ] Switch network off, create data via second device, turn network on. Confirm missed changes reconcile and no duplicate cards. No automatic retry of writes on disconnect; check server before resubmitting a timed-out write.
- [ ] Background and resume; changes reconcile. Log out A, sign in B; no A snapshot or socket events can appear. Suspend a test member and revoke their session; socket stops receiving authorized pushes.
- [ ] Test private post scope changes, admin manual distribution, post deletion, and user blocks. Confirm the REST API disallows unauthorized reads.
- [ ] Spotter catalog changes and live chat appear; background refresh must not interrupt the ongoing workout or LiveKit media.
- [ ] Measure foreground update latency and server query volume. Verify no self-induced refresh loop from `ensureUser`'s last-active updates. Re-deploy Render and check automatic reconnection.

## Rollback

Use `REALTIME_ENABLED=false` or deploy the prior backend (REST unchanged). The new migration is additive; leaving its triggers installed is safe for existing data, but it generates internal hints. To remove the triggers in a deliberate rollback, use a reviewed database migration rather than dropping app tables. Keep the original database backup and source archive.
