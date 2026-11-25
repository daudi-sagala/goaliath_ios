import SwiftUI

/// The only app-level navigation gate:
/// restoring -> WelcomeView (signed out) -> profile onboarding -> HomeView.
/// All protected API requests use the same Better Auth token as GoaliathAuthStore.
struct MainView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var auth = GoaliathAuthStore()
    @StateObject private var live = GoaliathLiveStore(api: GoaliathAPIClient(
        baseURL: GoaliathAuthConfig.apiBaseURL,
        bearerToken: { try GoaliathKeychain().loadToken() }
    ))

    var body: some View {
        GeometryReader { geometry in
            Group {
                if auth.restoring {
                    VStack(spacing: 16) {
                        ProgressView()
                        Text("Checking your session…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if auth.user != nil {
                    signedInContent(geometry: geometry)
                } else {
                    WelcomeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environmentObject(auth)
        .environmentObject(live)
        .task { await auth.restoreIfNeeded() }
        .task(id: auth.user?.id) {
            // Avoid showing a previous account's profile, cards, or schedule.
            live.clear()
            if let user = auth.user {
                await live.startRealtime(userID: user.id)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, let user = auth.user, !live.isPreviewMode {
                _Concurrency.Task { await live.startRealtime(userID: user.id) }
            } else if phase == .background { live.stopRealtime() }
        }
    }

    @ViewBuilder
    private func signedInContent(geometry: GeometryProxy) -> some View {
        if let profile = live.profile,
           live.isPreviewMode || profile.userId == auth.user?.id {
            if !live.isPreviewMode && profile.profilePictureOnboardingCompleted != true {
                ProfilePictureSetupView(
                    firstName: profile.firstName,
                    lastName: profile.lastName
                ) { selection in
                    try await live.completeProfilePictureOnboarding(selection)
                }
                .id(profile.userId)
            } else {
                homeContent(geometry: geometry)
            }
        } else if let error = live.errorMessage {
            VStack(spacing: 18) {
                ContentUnavailableView(
                    "Your account is signed in",
                    systemImage: "wifi.exclamationmark",
                    description: Text("We couldn't load your Goaliath data. \(error)")
                )
                Button("Retry loading Home") {
                    _Concurrency.Task { await live.refresh() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(live.loading)

                #if DEBUG
                Button("Preview Home with sample data") {
                    live.usePreviewData()
                }
                .buttonStyle(.bordered)
                .disabled(live.loading)
                Text("Development-only UI preview. It does not bypass sign-in or send changes to the server.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                #endif

                Button("Sign out") {
                    _Concurrency.Task { await auth.signOut() }
                }
                .foregroundStyle(.secondary)
            }
            .padding(28)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 14) {
                ProgressView()
                Text("Loading your Goaliath home…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Sign out") { _Concurrency.Task { await auth.signOut() } }
                    .font(.subheadline)
            }
        }
    }
    private func homeContent(geometry: GeometryProxy) -> some View {
        ZStack(alignment: .top) {
            HomeView(
                geometry: geometry,
                cardData: live.cards,
                scheduleActivities: live.isPreviewMode ? nil : live.schedule,
                onSetScheduleStatus: { activity, status in
                    _Concurrency.Task { @MainActor in
                        do { try await live.setActivityStatus(activity, to: status) }
                        catch { live.errorMessage = error.localizedDescription }
                    }
                },
                onSignOut: { _Concurrency.Task { await auth.signOut() } }
            )
            if !live.isPreviewMode && live.realtimeState != .connected {
                Text("Live updates reconnecting · data may be delayed")
                    .font(.caption2)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.regularMaterial, in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 4)
                    .allowsHitTesting(false)
            }
            #if DEBUG
            if !live.isPreviewMode && live.feedPolicyVersion != "owner-aware-v5.1" {
                Text("FEED API VERSION UNVERIFIED · Check Render deployment")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.orange.opacity(0.9), in: Capsule())
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
            #endif
            if live.isPreviewMode {
                Text("UI PREVIEW · Sample data · No server writes")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.75), in: Capsule())
                    .padding(.top, 8)
                    .allowsHitTesting(false)
                    .accessibilityLabel("UI preview, sample data. No server writes.")
            }
        }
    }
}
