import SwiftUI
import Combine

private struct DayProposalEditorSelection: Identifiable {
    let proposal: GoaliathDayProposal
    let isNew: Bool
    var id: UUID { proposal.id }
}
private struct DayDiscoverySelection: Identifiable {
    let proposal: GoaliathDayProposal
    let isNew: Bool
    var id: UUID { proposal.id }
}

/// Main entry point used by the existing Home and My Schedule routes.
/// The old wheel remains a separate editor for already committed activities.
struct GoaliathDesignYourDayView: View {
    let viewer: String
    var onProgressChanged: () -> Void = {}
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var day: Date
    @State private var calendarShown: Bool
    @State private var now = Date()
    @State private var style: GoaliathDayStyle = .balanced
    @State private var proposals: [GoaliathDayProposal] = []
    @State private var context: [GoaliathDayContextItem] = []
    @State private var catalog: [String:[GoaliathActivityCatalogItem]] = [:]
    @State private var favorites: Set<String> = []
    @State private var ready = false
    @State private var loaded = false
    @State private var loading = false
    @State private var saving = false
    @State private var pending: GoaliathDayPlanBatch?
    @State private var error: String?
    @State private var notice: String?
    @State private var catalogWarning = false
    @State private var refresh = 0
    @State private var showWheel = false
    @State private var showStyles = false
    @State private var edit: DayProposalEditorSelection?
    @State private var discovery: DayDiscoverySelection?
    @State private var confirmReplace: GoaliathDayStyle?
    @State private var replaceWithYesterday = false
    @State private var replaceWithRoutine = false
    @State private var rememberRoutine = false
    private let ticker = Timer.publish(every: 15,on:.main,in:.common).autoconnect()
    private let accent = Color(red:0.322,green:0.435,blue:0.647)
    private let background = Color(red:0.929,green:0.965,blue:0.976)

    init(viewer: String, initialDay: Date = Date(), chooseDate: Bool = false, onProgressChanged: @escaping () -> Void = {}) {
        self.viewer = viewer; self.onProgressChanged = onProgressChanged
        _day = State(initialValue: Calendar.current.startOfDay(for:initialDay))
        _calendarShown = State(initialValue:chooseDate)
    }
    private var accountOK: Bool { live.profile?.userId == viewer && !live.isPreviewMode }
    private var mutable: Bool { loaded && !loading && !saving && pending == nil && accountOK && day >= Calendar.current.startOfDay(for:now) }
    private var occupied: [GoaliathDayOccupied] {
        context.filter { $0.activity.status.isShownOnDailySchedule }.map { row in
            let item = row.activity
            return .init(kind:item.kind,startsAt:item.startsAt,endsAt:item.endsAt ?? item.startsAt.addingTimeInterval(3600))
        }
    }
    private var invalidCount: Int { proposals.filter { !valid($0) }.count }
    private func valid(_ p: GoaliathDayProposal) -> Bool {
        GoaliathDayRecommendationEngine.fits(p,day:day,now:now,occupied:occupied,drafts:proposals)
    }
    private var goals: [String] { live.profile?.activeGoals.map(\.title) ?? [] }
    private var dateTitle: String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
    private var queryID: String { "\(viewer)|\(day.timeIntervalSince1970)|\(refresh)" }
    private var hasRoutine: Bool {
        GoaliathDayLocalStore.read([GoaliathDayRoutineEntry].self,key:GoaliathDayLocalStore.routineKey(viewer,day))?.isEmpty == false
    }
    var body: some View {
        VStack(spacing:0) {
            header
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    if let error { errorPanel(error) }
                    if let notice { Label(notice,systemImage:"info.circle").font(.subheadline).foregroundStyle(.secondary) }
                    if loading && !loaded { ProgressView("Putting your day together…").frame(maxWidth:.infinity).padding(28) }
                    if loaded {
                        intro
                        if catalogWarning { Text("Some suggestions couldn't load. You can still reserve time or retry.").font(.caption).foregroundStyle(.secondary) }
                        if !context.isEmpty { existingSection }
                        proposedSection
                        if mutable { discoverySection }
                        if mutable && !proposals.isEmpty {
                            Toggle("Remember these activities for future \(day.formatted(.dateTime.weekday(.wide)))s",isOn:$rememberRoutine).font(.subheadline)
                            Text("Saves this weekday routine on this device. You can change it any time.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.padding(18)
            }
            footer
        }
        .background(background.ignoresSafeArea())
        .task(id:queryID) { await load(selectedDay:day) }
        .onReceive(ticker) { now = $0 }
        .onChange(of:scenePhase) { _, phase in if phase == .active && !saving { now = Date(); refresh += 1 } }
        .onReceive(NotificationCenter.default.publisher(for:.goaliathRealtimeDidChange)) { _ in if !saving && !showWheel && !loading { refresh += 1 } }
        .interactiveDismissDisabled(saving)
        .sheet(isPresented:$calendarShown) { calendarSheet }
        .sheet(isPresented:$showWheel,onDismiss:{ refresh += 1 }) {
            GoaliathDesignYourDayWheelView(viewer:viewer,initialDay:day,onProgressChanged:onProgressChanged)
        }
        .sheet(isPresented:$showStyles) { styleSheet }
        .sheet(item:$edit) { selection in
            DayProposalEditView(proposal:selection.proposal,day:day,occupied:occupied,others:proposals) { changed in
                replace(changed); edit = nil
            }
        }
        .sheet(item:$discovery) { selection in
            DayProposalDiscoveryView(proposal:selection.proposal,options:ranked(selection.proposal.kind),favorites:favorites,onFavorite:toggleFavorite) { changed in
                replace(changed); discovery = nil
            }
        }
        .confirmationDialog("Use the previous day's schedule?",isPresented:$replaceWithYesterday,titleVisibility:.visible) {
            Button("Copy yesterday") { copyYesterday() }
            Button("Cancel",role:.cancel) { }
        } message: { Text("Replaces unsaved suggestions only. Existing commitments and bookings are preserved.") }
        .confirmationDialog("Use your saved routine?",isPresented:$replaceWithRoutine,titleVisibility:.visible) {
            Button("Use routine") { applyRoutine() }
            Button("Cancel",role:.cancel) { }
        } message: { Text("Replaces unsaved suggestions only.") }
        .confirmationDialog("Replace your unsaved suggestions?",isPresented:Binding(get:{ confirmReplace != nil },set:{ if !$0 { confirmReplace = nil } }),titleVisibility:.visible) {
            Button("Create new suggestions") { if let next = confirmReplace { regenerate(next) }; confirmReplace = nil }
            Button("Keep my changes",role:.cancel) { confirmReplace = nil }
        } message: { Text("Already scheduled activities will not change.") }
    }
    private var header: some View {
        HStack(spacing:12) {
            GoaliathDesignDayCalendarTile(day:day).frame(width:51,height:58)
            VStack(alignment:.leading,spacing:3) {
                Text("Design Your Day").font(.system(.title2,design:.rounded,weight:.heavy))
                Text("\(dateTitle) · \(day.formatted(.dateTime.month(.wide).day()))").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength:0)
            Button { calendarShown = true } label: { Image(systemName:"calendar").font(.title2).frame(width:44,height:44) }.disabled(saving || pending != nil).accessibilityLabel("Choose day")
            Button { dismiss() } label: { Image(systemName:"xmark.circle.fill").font(.title2).frame(width:44,height:44) }.disabled(saving).accessibilityLabel("Close planner")
        }.padding(.horizontal,14).padding(.vertical,8).foregroundStyle(accent)
    }
    private var intro: some View {
        VStack(alignment:.leading,spacing:10) {
            Text(ready && proposals.isEmpty ? "Your day is ready." : "Your day, designed.").font(.system(.largeTitle,design:.rounded,weight:.bold))
            Text(ready && proposals.isEmpty ? "Make changes whenever you need." : "Keep what works. Change only what you want.").foregroundStyle(.secondary)
            if mutable {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:8) {
                        Button { showStyles = true } label: { Label(style.title,systemImage:style.icon) }.buttonStyle(.borderedProminent).tint(accent)
                        Button { replaceWithYesterday = true } label: { Label("Copy yesterday",systemImage:"doc.on.doc") }.buttonStyle(.bordered)
                        if hasRoutine {
                            Menu {
                                Button("Use saved routine",systemImage:"repeat") { replaceWithRoutine = true }
                                Button("Forget this weekday routine",systemImage:"trash",role:.destructive) {
                                    GoaliathDayLocalStore.write([GoaliathDayRoutineEntry](),key:GoaliathDayLocalStore.routineKey(viewer,day)); refresh += 1
                                }
                            } label: { Label("Usual routine",systemImage:"repeat") }.buttonStyle(.bordered)
                        }
                        Button { confirmReplace = style } label: { Label("New ideas",systemImage:"shuffle") }.buttonStyle(.bordered)
                    }
                }.tint(accent)
            }
        }
    }
    private var existingSection: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Label("Already on your schedule",systemImage:"lock.fill").font(.headline)
                Spacer()
                Button("Edit in timeline") { showWheel = true }.font(.caption.bold()).disabled(saving || pending != nil)
            }
            ForEach(context) { row in
                let item = row.activity
                HStack(spacing:10) {
                    Text(item.startsAt.formatted(.dateTime.hour().minute())).font(.caption.weight(.semibold)).frame(width:72,alignment:.leading)
                    VStack(alignment:.leading,spacing:4) {
                        Text(item.title).font(.subheadline.bold())
                        Text(item.status.title + (row.managedBooking ? " · Spotter booking" : "")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(); Image(systemName:"checkmark.circle.fill").foregroundStyle(.green)
                }.padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:14))
            }
        }.foregroundStyle(accent)
    }
    private var proposedSection: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(proposals.isEmpty ? "Open space" : "Your proposed activities").font(.headline)
                Spacer()
                if mutable { Button { addCustom(.activity) } label: { Label("Add",systemImage:"plus.circle.fill") }.font(.subheadline.bold()) }
            }
            if proposals.isEmpty {
                Text(ready ? "No unsaved suggestions." : "Nothing else needs to be scheduled. Add something if you like, or confirm the day.").font(.subheadline).foregroundStyle(.secondary).padding(.vertical,8)
            }
            ForEach(proposals.sorted(by:{ $0.startsAt < $1.startsAt })) { p in proposalRow(p) }
        }.tint(accent)
    }
    private func proposalRow(_ p: GoaliathDayProposal) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack(alignment:.top,spacing:10) {
                VStack(alignment:.leading,spacing:4) {
                    Text(p.startsAt.formatted(.dateTime.hour().minute())).font(.caption.bold()).foregroundStyle(accent)
                    Text("\(p.minutes) min").font(.caption2).foregroundStyle(.secondary)
                }.frame(width:69,alignment:.leading)
                if let item = catalog[p.kind.rawValue]?.first(where:{ $0.id == p.sourceId }) {
                    GoaliathDesignDayCatalogPhoto(item:item).frame(width:76,height:76).clipShape(RoundedRectangle(cornerRadius:12))
                } else {
                    Image(systemName:kindIcon(p.kind)).font(.title2).foregroundStyle(accent).frame(width:60,height:65).background(accent.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(p.title).font(.subheadline.bold()).fixedSize(horizontal:false,vertical:true)
                    Text(p.slot + " · " + p.reason).font(.caption).foregroundStyle(.secondary)
                    if !valid(p) { Label("Adjust time or remove",systemImage:"exclamationmark.circle").font(.caption).foregroundStyle(.orange) }
                    if let item = catalog[p.kind.rawValue]?.first(where:{ $0.id == p.sourceId }), let duration = item.durationMinutes, duration > p.minutes {
                        Text("Catalog estimate: \(duration) min — adjust if needed").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength:0)
            }
            if mutable {
                HStack(spacing:12) {
                    if GoaliathDayRecommendationEngine.catalogKinds.contains(p.kind) {
                        Button { shuffle(p) } label: { Label("Another",systemImage:"shuffle") }.disabled(ranked(p.kind).count < 1)
                        Button { discovery = .init(proposal:p,isNew:false) } label: { Label("Browse",systemImage:"square.stack") }
                    }
                    Spacer(minLength:0)
                    Button { edit = .init(proposal:p,isNew:false) } label: { Image(systemName:"slider.horizontal.3") }.accessibilityLabel("Edit \(p.title)")
                    Menu {
                        Button("Decide later",systemImage:"clock") { var next = p; next.reserve(); replace(next) }
                        Button("Remove",systemImage:"trash",role:.destructive) { proposals.removeAll { $0.id == p.id }; persist() }
                    } label: { Image(systemName:"ellipsis.circle").font(.title3) }.accessibilityLabel("More options for \(p.title)")
                }.font(.caption.weight(.semibold)).foregroundStyle(accent).buttonStyle(.borderless)
            }
        }.padding(12).background(.regularMaterial,in:RoundedRectangle(cornerRadius:18))
    }
    private var discoverySection: some View {
        VStack(alignment:.leading,spacing:10) {
            Text("Something extra?").font(.headline)
            Text("Discover something you might enjoy. Nothing is added unless you choose it.").font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:10) {
                    ForEach(GoaliathDayRecommendationEngine.catalogKinds) { kind in
                        if let item = ranked(kind).first {
                            Button { addDiscovery(kind,item:item) } label: {
                                VStack(alignment:.leading,spacing:6) {
                                    GoaliathDesignDayCatalogPhoto(item:item).frame(width:137,height:105).clipShape(RoundedRectangle(cornerRadius:12))
                                    Text(item.title).font(.caption.bold()).lineLimit(2).frame(width:137,alignment:.leading)
                                    Label("Explore",systemImage:"plus.circle").font(.caption).foregroundStyle(accent)
                                }.padding(8).background(.regularMaterial,in:RoundedRectangle(cornerRadius:16))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
    private var footer: some View {
        VStack(spacing:9) {
            if saving { ProgressView("Saving your day…") }
            else if pending != nil {
                Button { save() } label: { Label("Check / retry confirmation",systemImage:"arrow.clockwise").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).tint(accent).disabled(!accountOK)
                Text("The last result is unconfirmed. Retry uses the same activity IDs to avoid duplicates. You can close and return to this date later.").font(.caption).foregroundStyle(.secondary)
            } else {
                Button { save() } label: {
                    Label(ready && proposals.isEmpty ? "Done" : "This looks good!",systemImage:"checkmark.circle.fill").font(.headline).frame(maxWidth:.infinity).padding(7)
                }.buttonStyle(.borderedProminent).tint(accent).disabled(!loaded || loading || !accountOK || invalidCount > 0 || day < Calendar.current.startOfDay(for:now))
                if invalidCount > 0 { Text("\(invalidCount) activities need a time adjustment.").font(.caption).foregroundStyle(.orange) }
                Button { showWheel = true } label: { Label("Fine-tune scheduled activities",systemImage:"calendar.day.timeline.left") }.font(.subheadline.weight(.medium)).disabled(saving || !loaded)
            }
            Label("Private until you choose to share elsewhere",systemImage:"lock.fill").font(.caption2).foregroundStyle(.secondary)
        }.padding(14).background(.regularMaterial).tint(accent)
    }
    private func errorPanel(_ message: String) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Label(message,systemImage:"exclamationmark.triangle").font(.subheadline)
            Button("Refresh") { refresh += 1 }.font(.caption.bold()).disabled(saving)
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(.orange.opacity(0.12),in:RoundedRectangle(cornerRadius:12))
    }
    private var calendarSheet: some View {
        VStack(spacing:16) {
            HStack { Text("Choose a day").font(.title2.bold()); Spacer(); Button("Done") { calendarShown = false } }
            DatePicker("Day",selection:Binding(get:{day},set:{ changeDay($0) }),displayedComponents:.date).datePickerStyle(.graphical)
            HStack {
                Button("Today") { changeDay(Date()); calendarShown = false }
                Button("Tomorrow") { if let next = Calendar.current.date(byAdding:.day,value:1,to:Date()) { changeDay(next) }; calendarShown = false }
            }.buttonStyle(.bordered)
        }.padding(20).presentationDetents([.large])
    }
    private var styleSheet: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("What kind of day?").font(.title.bold())
            Text("Choose a starting point. Your existing commitments stay in place.").foregroundStyle(.secondary)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12) {
                ForEach(GoaliathDayStyle.allCases) { next in
                    Button { showStyles = false; confirmReplace = next } label: {
                        VStack(alignment:.leading,spacing:8) {
                            Image(systemName:next.icon).font(.title2)
                            Text(next.title).font(.headline)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(16).background(accent.opacity(0.09),in:RoundedRectangle(cornerRadius:16))
                    }.buttonStyle(.plain).foregroundStyle(accent)
                }
            }
            Spacer()
            Button("Cancel") { showStyles = false }.frame(maxWidth:.infinity)
        }.padding(22).presentationDetents([.medium,.large])
    }
    private func kindIcon(_ kind: TimelineCreationKind) -> String {
        switch kind { case .meal: return "fork.knife"; case .workout: return "figure.run"; case .task: return "checkmark.square"; default: return "sparkles" }
    }
    private func ranked(_ kind: TimelineCreationKind) -> [GoaliathActivityCatalogItem] {
        GoaliathDayRecommendationEngine.ranked(catalog[kind.rawValue] ?? [],favorites:favorites,goals:goals)
    }
    private func toggleFavorite(_ id: String) {
        guard accountOK else { return }
        if favorites.contains(id) { favorites.remove(id) } else { favorites.insert(id) }
        GoaliathDayLocalStore.write(favorites,key:GoaliathDayLocalStore.favoriteKey(viewer))
    }
    private func changeDay(_ date: Date) {
        guard !saving && pending == nil else { return }
        let nextDay = Calendar.current.startOfDay(for:date)
        guard nextDay != day else { return }
        if loaded { persist() }; day = nextDay; loaded = false; loading = false; proposals = []; context = []; error = nil; notice = nil; rememberRoutine = false
    }
    @MainActor private func load(selectedDay: Date) async {
        guard accountOK && !saving else { return }
        loading = true; error = nil; now = Date()
        defer { if selectedDay == day && !_Concurrency.Task.isCancelled { loading = false } }
        let saved = GoaliathDayLocalStore.read(GoaliathDayDraftState.self,key:GoaliathDayLocalStore.draftKey(viewer,selectedDay))
        // Recover pending batch before any network request, even when offline.
        pending = saved?.pending
        if let saved { proposals = saved.proposals; style = saved.style }
        do {
            let result = try await live.dayPlanContext(day:selectedDay,expectedViewer:viewer)
            guard !_Concurrency.Task.isCancelled && selectedDay == day && accountOK else { return }
            var fetched: [String:[GoaliathActivityCatalogItem]] = [:]
            var failed = false
            for kind in GoaliathDayRecommendationEngine.catalogKinds {
                do { fetched[kind.rawValue] = try await live.composerActivities(kind:kind.rawValue,search:"") }
                catch { failed = true }
                guard !_Concurrency.Task.isCancelled && selectedDay == day && accountOK else { return }
            }
            context = result; catalog = fetched; catalogWarning = failed
            favorites = GoaliathDayLocalStore.read(Set<String>.self,key:GoaliathDayLocalStore.favoriteKey(viewer)) ?? []
            ready = GoaliathDayPlanningPolicy.load(viewer:viewer,day:selectedDay).ready
            if let saved { proposals = saved.proposals; style = saved.style; pending = saved.pending }
            else if !ready && selectedDay >= Calendar.current.startOfDay(for:now) {
                style = GoaliathDayLocalStore.read(GoaliathDayStyle.self,key:"goaliath.dayStyle.v4.\(viewer)") ?? .balanced
                if let routine = GoaliathDayLocalStore.read([GoaliathDayRoutineEntry].self,key:GoaliathDayLocalStore.routineKey(viewer,day)),!routine.isEmpty {
                    proposals = GoaliathDayRecommendationEngine.reuse(routine,day:day,now:now,occupied:occupied,catalog:catalog)
                } else { proposals = generate(style) }
            } else { proposals = [] }
            loaded = true; persist()
        } catch {
            guard !_Concurrency.Task.isCancelled && selectedDay == day else { return }
            loaded = false; self.error = "Couldn't load your schedule. \(error.localizedDescription)"
        }
    }
    private func generate(_ next: GoaliathDayStyle, excluding: Set<String> = []) -> [GoaliathDayProposal] {
        let alternatives = catalog.mapValues { items in
            let remaining = items.filter { !excluding.contains($0.id) }
            return remaining.isEmpty ? items : remaining
        }
        return GoaliathDayRecommendationEngine.suggest(day:day,now:Date(),style:next,occupied:occupied,catalog:alternatives,favorites:favorites,goals:goals)
    }
    private func regenerate(_ next: GoaliathDayStyle) {
        guard mutable else { return }; let previous = Set(proposals.compactMap(\.sourceId)); style = next; GoaliathDayLocalStore.write(next,key:"goaliath.dayStyle.v4.\(viewer)"); proposals = generate(next,excluding:previous); notice = nil; persist()
    }
    private func replace(_ p: GoaliathDayProposal) {
        guard mutable else { return }
        if let i = proposals.firstIndex(where:{ $0.id == p.id }) { proposals[i] = p }
        else if proposals.count < 30 { proposals.append(p) }
        persist()
    }
    private func shuffle(_ p: GoaliathDayProposal) {
        let options = ranked(p.kind); guard !options.isEmpty else { return }
        let index = options.firstIndex(where:{ $0.id == p.sourceId }).map { ($0+1)%options.count } ?? 0
        var next = p; next.choose(options[index]); replace(next)
    }
    private func openSlot(kind: TimelineCreationKind,title: String,minutes: Int) -> GoaliathDayProposal? {
        guard mutable, proposals.count < 30, let interval = Calendar.current.dateInterval(of:.day,for:day) else { return nil }
        let earliest = max(interval.start,Date()); let nextMinute = Date(timeIntervalSince1970:ceil(earliest.timeIntervalSince1970/900)*900)
        var start = max(interval.start,nextMinute)
        while start < interval.end {
            let p = GoaliathDayProposal(kind:kind,title:title,slot:kind.title,startsAt:start,endsAt:start.addingTimeInterval(Double(minutes*60)),reason:"Your choice")
            if GoaliathDayRecommendationEngine.fits(p,day:day,now:Date(),occupied:occupied,drafts:proposals) { return p }
            start = start.addingTimeInterval(900)
        }
        notice = "No suitable free time remains. Adjust your existing suggestions or choose another day."; return nil
    }
    private func addCustom(_ kind: TimelineCreationKind) {
        if let p = openSlot(kind:kind,title:"New activity",minutes:30) { edit = .init(proposal:p,isNew:true) }
    }
    private func addDiscovery(_ kind: TimelineCreationKind,item: GoaliathActivityCatalogItem) {
        if var p = openSlot(kind:kind,title:item.title,minutes:item.durationMinutes ?? 30) { p.choose(item); discovery = .init(proposal:p,isNew:true) }
    }
    private func applyRoutine() {
        guard mutable,let routine = GoaliathDayLocalStore.read([GoaliathDayRoutineEntry].self,key:GoaliathDayLocalStore.routineKey(viewer,day)) else { return }
        let extra = GoaliathDayRecommendationEngine.reuse(routine,day:day,now:Date(),occupied:occupied,catalog:catalog)
        proposals = Array(extra.prefix(30)); notice = "Added \(extra.count) routine activities where time was available."; persist()
    }
    private func copyYesterday() {
        guard mutable,let yesterday = Calendar.current.date(byAdding:.day,value:-1,to:day) else { return }
        let selected = day; loading = true
        _Concurrency.Task { @MainActor in
            defer { if selected == day { loading = false } }
            do {
                let rows = try await live.dayPlanContext(day:yesterday,expectedViewer:viewer)
                guard selected == day && accountOK else { return }
                let routines = rows.compactMap { routineEntry($0,on:yesterday) }
                let occupiedNow = occupied
                let extra = GoaliathDayRecommendationEngine.reuse(routines,day:day,now:Date(),occupied:occupiedNow,catalog:catalog)
                proposals = Array(extra.prefix(30))
                notice = "Copied \(extra.count) available activities from the previous day. Conflicts and Spotter bookings were skipped."; persist()
            } catch { self.error = "Couldn't copy the previous day. \(error.localizedDescription)" }
        }
    }
    private func routineEntry(_ row: GoaliathDayContextItem,on date: Date) -> GoaliathDayRoutineEntry? {
        let a = row.activity
        guard !row.managedBooking,Calendar.current.isDate(a.startsAt,inSameDayAs:date),[.meal,.workout,.task,.activity].contains(a.kind),let end = a.endsAt else { return nil }
        // Unlinked workouts are copied as time reservations, not as purchased programs.
        let title = a.kind == .workout && row.sourceId == nil ? "Workout" : a.title
        let notes = a.kind == .workout && row.sourceId == nil ? "" : a.details
        return GoaliathDayRecommendationEngine.entry(.init(kind:a.kind,title:title,details:notes,slot:a.kind.title,startsAt:a.startsAt,endsAt:end,sourceId:row.sourceId))
    }
    private func persist() {
        guard accountOK else { return }
        GoaliathDayLocalStore.write(GoaliathDayDraftState(proposals:proposals,style:style,pending:pending),key:GoaliathDayLocalStore.draftKey(viewer,day))
    }
    private func markReady() {
        var progress = GoaliathDayPlanningPolicy.load(viewer:viewer,day:day); progress.ready = true
        GoaliathDayPlanningPolicy.save(progress,viewer:viewer,day:day); ready = true; onProgressChanged()
    }
    private func save() {
        guard accountOK && !saving && !loading else { return }
        if pending == nil {
            now = Date()
            guard mutable, invalidCount == 0 else { return }
            if proposals.isEmpty { markReady(); dismiss(); return }
            guard let interval = Calendar.current.dateInterval(of:.day,for:day) else { return }
            pending = .init(from:interval.start,to:interval.end,items:proposals); persist()
        }
        guard let batch = pending else { return }
        saving = true; error = nil
        _Concurrency.Task { @MainActor in
            defer { saving = false }
            do {
                let result = try await live.confirmDayPlan(batch,expectedViewer:viewer)
                guard accountOK else { return }
                // Receipt may be a retry of a committed request; respect current backend status.
                if rememberRoutine {
                    let entries = context.compactMap { routineEntry($0,on:day) } + batch.items.map { GoaliathDayRecommendationEngine.entry($0) }
                    GoaliathDayLocalStore.write(entries,key:GoaliathDayLocalStore.routineKey(viewer,day))
                }
                pending = nil; proposals = []; persist(); markReady()
                notice = "\(result.count) activities confirmed. Your day is ready."
                saving = false; loaded = false; refresh += 1
            } catch let e as GoaliathAPIError where e.status == 400 || e.status == 409 {
                guard accountOK else { return }
                // A validated transactional rejection means no new rows were committed.
                // Reconcile against the real day before allowing edits.
                do {
                    let fresh = try await live.dayPlanContext(day:day,expectedViewer:viewer)
                    guard accountOK else { return }
                    let ids = Set(fresh.map{ $0.id.lowercased() })
                    proposals = batch.items.filter { !ids.contains($0.id.uuidString.lowercased()) }
                    context = fresh; pending = nil; persist(); error = e.localizedDescription
                } catch { self.error = "Couldn't verify the result. Retry confirmation before changing your plan." }
            } catch {
                self.error = "Couldn't confirm the result. Retry safely using the same plan. \(error.localizedDescription)"
            }
        }
    }
}

private struct DayProposalEditView: View {
    @State var proposal: GoaliathDayProposal
    let day: Date
    let occupied: [GoaliathDayOccupied]
    let others: [GoaliathDayProposal]
    let onSave: (GoaliathDayProposal) -> Void
    @Environment(\.dismiss) private var dismiss
    private var minutes: Binding<Int> { Binding(get:{proposal.minutes},set:{proposal.endsAt = proposal.startsAt.addingTimeInterval(Double($0*60))}) }
    private var start: Binding<Date> { Binding(get:{proposal.startsAt},set:{ let length = proposal.minutes; proposal.startsAt = $0; proposal.endsAt = $0.addingTimeInterval(Double(length*60)) }) }
    private var valid: Bool { GoaliathDayRecommendationEngine.fits(proposal,day:day,now:Date(),occupied:occupied,drafts:others) }
    var body: some View {
        NavigationStack {
            Form {
                Section("Activity") {
                    TextField("Title",text:$proposal.title)
                    Picker("Type",selection:Binding(get:{proposal.kind},set:{ proposal.kind = $0; proposal.sourceId = nil })) {
                        ForEach([TimelineCreationKind.meal,.workout,.task,.activity]) { kind in Text(kind.title).tag(kind) }
                    }.disabled(proposal.sourceId != nil)
                    TextField("Notes",text:$proposal.details,axis:.vertical).lineLimit(3...6)
                    if proposal.sourceId != nil { Text("Linked catalog content is preserved. Use Browse or Decide later to change it.").font(.caption) }
                }
                Section("Time") {
                    DatePicker("Starts",selection:start,displayedComponents:.hourAndMinute)
                    Stepper("Duration: \(proposal.minutes) min",value:minutes,in:1...1440,step:5)
                    Text("Ends \(proposal.endsAt.formatted(.dateTime.hour().minute()))")
                    if !valid { Text("Choose a future time on this day, without overlapping other activities, and enter a valid title.").foregroundStyle(.orange).font(.caption) }
                }
            }
            .navigationTitle("Make it yours").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Apply") { onSave(proposal) }.disabled(!valid) }
            }
        }
    }
}

private struct DayProposalDiscoveryView: View {
    let proposal: GoaliathDayProposal
    let options: [GoaliathActivityCatalogItem]
    @State var favorites: Set<String>
    let onFavorite: (String) -> Void
    let onChoose: (GoaliathDayProposal) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var index = 0
    private var current: GoaliathActivityCatalogItem? { options.indices.contains(index) ? options[index] : nil }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Text(proposal.slot).font(.largeTitle.bold())
                    Text("\(proposal.startsAt.formatted(.dateTime.hour().minute())) · \(proposal.minutes) min reserved").foregroundStyle(.secondary)
                    if let current {
                        GoaliathDesignDayCatalogPhoto(item:current).frame(height:285).clipShape(RoundedRectangle(cornerRadius:24))
                            .gesture(DragGesture(minimumDistance:35).onEnded { value in
                                if value.translation.width < -55 { next() }
                                else if value.translation.width > 55 { select(current) }
                            })
                        Text(current.title).font(.title2.bold())
                        Text(current.description).foregroundStyle(.secondary)
                        if let duration = current.durationMinutes { Text("Catalog estimate: \(duration) min").font(.caption) }
                        HStack(spacing:14) {
                            Button { next() } label: { Label("Another",systemImage:"shuffle").frame(maxWidth:.infinity) }.buttonStyle(.bordered)
                            Button { onFavorite(current.id); if favorites.contains(current.id) { favorites.remove(current.id) } else { favorites.insert(current.id) } } label: { Image(systemName:favorites.contains(current.id) ? "heart.fill" : "heart").foregroundStyle(.pink) }.buttonStyle(.bordered).accessibilityLabel("Favorite")
                            Button { select(current) } label: { Label("Use this",systemImage:"checkmark").frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent)
                        }
                        Text("Swipe left for another idea or right to choose this one.").font(.caption).foregroundStyle(.secondary)
                        Divider()
                        Text("Browse all").font(.headline)
                        ForEach(options) { item in
                            Button { select(item) } label: {
                                HStack {
                                    GoaliathDesignDayCatalogPhoto(item:item).frame(width:52,height:52).clipShape(RoundedRectangle(cornerRadius:9))
                                    Text(item.title).font(.subheadline); Spacer(); Image(systemName:"plus.circle")
                                }
                            }.buttonStyle(.plain)
                        }
                    } else { Text("No catalog suggestions available. You can reserve the time instead.") }
                    Button("Decide later") { var p = proposal; p.reserve(); onChoose(p) }.frame(maxWidth:.infinity).buttonStyle(.bordered)
                }.padding(20)
            }.navigationTitle("Discover activities").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.cancellationAction) { Button("Cancel") { dismiss() } } }
        }.onAppear { index = options.firstIndex(where:{ $0.id == proposal.sourceId }) ?? 0 }
    }
    private func next() { if !options.isEmpty { index = (index+1)%options.count } }
    private func select(_ item: GoaliathActivityCatalogItem) { var p = proposal; p.choose(item); onChoose(p) }
}
