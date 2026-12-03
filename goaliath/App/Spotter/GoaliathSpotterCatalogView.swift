import SwiftUI
import Combine

/// Used from Add to Timeline: selecting an offering does not claim a seat.
/// The seat is reserved in the authenticated, atomic /v1/spotter/book call.
struct GoaliathSpotterCatalogView: View {
    @State private var realtimeRevision = 0
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    let onSelect: (SpotterOffering) -> Void

    @State private var selectedKind: SpotterKind = .onDemand
    @State private var offerings: [SpotterOffering] = []
    @State private var trainerClasses: [SpotterOffering] = []
    @State private var loading = true
    @State private var problem: String?

    private let ink = Color(red: 0.149, green: 0.231, blue: 0.333)
    private let accent = Color(red: 0.08, green: 0.61, blue: 0.42)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Move toward your goals with Goaliath Spotter.")
                        .font(.title2.bold()).foregroundStyle(ink)
                    Text(selectedKind.detail).font(.subheadline).foregroundStyle(.secondary)
                    if !trainerClasses.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Trainer studio").font(.headline).foregroundStyle(ink)
                            ForEach(trainerClasses) { offer in
                                NavigationLink {
                                    if offer.kind == .partners { GoaliathPartnerAttendanceView(offering: offer, api: live.api) } else { GoaliathSpotterLiveView(offering: offer, api: live.api) }
                                } label: {
                                    Label("\(offer.kind == .partners ? "Attendance" : "Lead") · \(offer.title)", systemImage: offer.kind == .partners ? "checklist" : "video.badge.waveform")
                                        .font(.subheadline.bold())
                                }
                            }
                        }
                        .padding(14)
                        .background(.white, in: RoundedRectangle(cornerRadius: 15))
                    }
                    Picker("Workout format", selection: $selectedKind) {
                        ForEach(SpotterKind.allCases) { kind in Text(kind.title).tag(kind) }
                    }.pickerStyle(.segmented)
                    if loading {
                        ProgressView("Loading classes…").frame(maxWidth: .infinity).padding(35)
                    } else if let problem {
                        ContentUnavailableView("Cannot load Spotter", systemImage: "wifi.exclamationmark", description: Text(problem))
                        Button("Try again") { _Concurrency.Task { await reload() } }.buttonStyle(.borderedProminent)
                    } else if visible.isEmpty {
                        ContentUnavailableView("No sessions yet", systemImage: selectedKind.icon,
                            description: Text("New \(selectedKind.title.lowercased()) workouts will appear here when published."))
                    } else {
                        ForEach(visible) { offer in
                            Button {
                                onSelect(offer)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack {
                                        Image(systemName: offer.kind.icon).foregroundStyle(accent)
                                        Text(offer.title).font(.headline).foregroundStyle(ink)
                                        Spacer(minLength: 4)
                                        Text(offer.priceLabel).font(.caption.weight(.bold)).foregroundStyle(accent)
                                    }
                                    if !offer.description.isEmpty {
                                        Text(offer.description).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    if let startsAt = offer.startsAt {
                                        Label(startsAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                                    }
                                    if !offer.trainerName.isEmpty {
                                        Label(offer.trainerName, systemImage: "person.crop.circle")
                                    }
                                    if offer.liveFormat == "one_to_one" { Label("One-to-one training", systemImage: "person.2") }
                                    if offer.kind == .partners {
                                        Text(offer.partnerName).font(.subheadline.weight(.semibold))
                                        if !offer.location.isEmpty { Label(offer.location, systemImage: "mappin") }
                                        Text("Partner registration is completed with the venue.")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    if offer.priceCents > 0 {
                                        Text("Requires verified access before booking. Purchases are not enabled in this build.")
                                            .font(.caption).foregroundStyle(.orange)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(15)
                                .background(.white, in: RoundedRectangle(cornerRadius: 18))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(20)
            }
            .background(Color(red: 0.929, green: 0.965, blue: 0.976).ignoresSafeArea())
            .navigationTitle("Goaliath Spotter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } } }
        }
         .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { notice in
            let domains = notice.userInfo?["domains"] as? Set<String> ?? []
            if !domains.isDisjoint(with: ["spotter"]) { realtimeRevision &+= 1 }
        }
        .task(id: realtimeRevision) { await reload() }
    }

    private var visible: [SpotterOffering] { offerings.filter { $0.kind == selectedKind } }
    private func reload() async {
        loading = offerings.isEmpty
        defer { loading = false }
        do {
            let response: SpotterCatalogEnvelope = try await live.api.request("v1/spotter/offerings")
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            offerings = response.offerings
            let classes: SpotterCatalogEnvelope? = try? await live.api.request("v1/spotter/trainer/classes")
            guard !_Concurrency.Task<Never, Never>.isCancelled else { return }
            trainerClasses = classes?.offerings ?? []
            problem = nil
        } catch {
            if !_Concurrency.Task<Never, Never>.isCancelled { problem = error.localizedDescription }
        }
    }
}


/// Only trainer accounts assigned to this offering can access or mark attendance.
struct GoaliathPartnerAttendanceView: View {
    let offering: SpotterOffering
    let api: GoaliathAPIClient
    @State private var rows: [SpotterAttendance] = []
    @State private var problem: String?
    @State private var busy = false
    @State private var selected: SpotterAttendance?
    var body: some View {
        List {
            if let problem { Text(problem).foregroundStyle(.red) }
            if rows.isEmpty { Text("No registrations to display.").foregroundStyle(.secondary) }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 8) {
                    Text(row.memberName).font(.headline)
                    Text(row.status == "completed" ? "Completed · \(row.completionSource ?? "legacy record")" : row.status).font(.caption)
                    if row.status != "completed" {
                        Button("Record completed attendance") { selected = row }.disabled(busy || Date() < (offering.startsAt ?? .distantFuture))
                    }
                }
            }
        }
        .navigationTitle("Partner attendance")
        .task { await reload() }
        .refreshable { await reload() }
        .alert("Confirm completed attendance", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), presenting: selected) { row in
            Button("Confirm") { _Concurrency.Task { await complete(row) } }
            Button("Cancel", role: .cancel) {}
        } message: { row in Text("Confirm that \(row.memberName) completed this class.") }
    }
    private func reload() async {
        do { let response: SpotterAttendanceEnvelope = try await api.request("v1/spotter/trainer/partner/\(offering.id)/attendance"); rows = response.attendance; problem = nil }
        catch { problem = error.localizedDescription }
    }
    private func complete(_ row: SpotterAttendance) async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do { let _: SpotterBookingStatusEnvelope = try await api.request("v1/spotter/trainer/partner/\(row.activityId)/complete", method: "POST"); await reload() }
        catch { problem = error.localizedDescription }
    }
}
