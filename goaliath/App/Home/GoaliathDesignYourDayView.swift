import SwiftUI
import Combine

private struct DesignDaySuggestion: Identifiable {
    let title: String
    let kind: TimelineCreationKind
    let minutes: Int
    let icon: String
    var id: String { title }
}

private struct DesignDayDraft: Identifiable {
    let id = UUID()
    let hour: Date
    let title: String
    let kind: TimelineCreationKind
    let minutes: Int
}

/// A guided planner. An hour being reviewed is not an activity being completed.
struct GoaliathDesignYourDayView: View {
    let viewer: String
    var onProgressChanged: () -> Void = {}
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = Calendar.current.startOfDay(for: Date())
    @State private var now = Date()
    @State private var focus: Date?
    @State private var progress = GoaliathDayPlanningProgress()
    @State private var items: [GoaliathScheduleActivity] = []
    @State private var loadedDay: Date?
    @State private var failure: String?
    @State private var refreshID = 0
    @State private var title = ""
    @State private var composer: DesignDayDraft?
    @State private var showCalendar = false
    @State private var confirmReady = false
    @State private var detail: GoaliathScheduleActivity?
    @FocusState private var typing: Bool
    private let ticker = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
    private let ink = Color(red: 0.149, green: 0.231, blue: 0.333)
    private let accent = Color(red: 0.322, green: 0.435, blue: 0.647)
    private let background = Color(red: 0.929, green: 0.965, blue: 0.976)

    private var hours: [Date] { GoaliathDayPlanningPolicy.hours(for: day) }
    private var availableHours: [Date] { hours.filter { canPlan($0) } }
    private var readyToWrite: Bool { loadedDay == day && failure == nil && !live.isPreviewMode && live.profile?.userId == viewer }
    private var canCompose: Bool { readyToWrite && (focus.map { canPlan($0) } ?? false) }
    private var isPastDay: Bool { day < Calendar.current.startOfDay(for: now) }
    private var queryKey: String {
        // Re-query the selected day when Socket.IO updates the live schedule, or on explicit retry.
        let signature = live.schedule.map { "\($0.id)|\($0.title)|\($0.startsAt.timeIntervalSince1970)|\($0.endsAt?.timeIntervalSince1970 ?? 0)|\($0.status.rawValue)" }.joined(separator: ";")
        return "\(day.timeIntervalSince1970)|\(refreshID)|\(signature)"
    }
    private func canPlan(_ hour: Date) -> Bool {
        !GoaliathDayPlanningPolicy.availableStarts(in: hour, now: now).isEmpty
    }
    private func starts(in hour: Date) -> [GoaliathScheduleActivity] {
        items.filter { GoaliathDayPlanningPolicy.containsStart($0.startsAt, in: hour) && $0.status.isShownOnDailySchedule }
            .sorted { $0.startsAt < $1.startsAt }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let failure {
                HStack {
                    Text(failure).font(.caption)
                    Spacer()
                    Button("Retry") { refreshID += 1 }.font(.caption.bold())
                }.padding(12).background(.orange.opacity(0.12))
            } else if loadedDay != day {
                ProgressView("Loading your activities…").font(.caption).padding(8)
            }
            timeline
            dock
        }
        .foregroundStyle(ink)
        .background(background.ignoresSafeArea())
        .onAppear { resetDay() }
        .onChange(of: day) { _, _ in resetDay() }
        .onReceive(ticker) { time in
            now = time
            if let focus, !canPlan(focus), !isPastDay, composer == nil, !typing {
                self.focus = GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: time) ?? availableHours.first
            }
        }
        .task(id: queryKey) { await reload(day) }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { _ in refreshID += 1 }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date(); refreshID += 1 }
        }
        .sheet(isPresented: $showCalendar) {
            VStack(spacing: 16) {
                HStack {
                    Text("Choose a day").font(.title2.bold())
                    Spacer()
                    Button("Done") { showCalendar = false }.font(.headline)
                }
                DatePicker("Day", selection: Binding(get: { day }, set: { day = Calendar.current.startOfDay(for: $0) }), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                Button("Today") { day = Calendar.current.startOfDay(for: Date()); showCalendar = false }
                    .buttonStyle(.bordered)
            }.padding(20).presentationDetents([.medium, .large])
        }
        .sheet(item: $composer, onDismiss: { loadedDay = nil; refreshID += 1 }) { draft in
            DesignDayActivityEditor(draft: draft) { input in
                let item = try await live.designDayCreate(input, expectedViewer: viewer)
                if Calendar.current.isDate(item.startsAt, inSameDayAs: day), !items.contains(where: { $0.id == item.id }) {
                    items.append(item)
                }
                title = ""
                refreshID += 1
            }
            .presentationDetents([.large])
        }
        .sheet(item: $detail, onDismiss: { refreshID += 1 }) { activity in
            // Existing detail/status/Spotter functionality; no duplicate execution workflow.
            GoaliathPinnedActivityDetailView(activity: activity, onChangeStatus: { status in
                _Concurrency.Task { @MainActor in
                    do { try await live.setActivityStatus(activity, to: status); detail = nil; refreshID += 1 }
                    catch { failure = error.localizedDescription; detail = nil }
                }
            }, canUpdateStatus: readyToWrite,
            onEditActivity: readyToWrite && [.scheduled, .confirmed, .inProgress].contains(activity.status) && activity.kind != .workout ? { title, details, start, end, location in
                _Concurrency.Task { @MainActor in
                    do {
                        try await live.editActivity(id: activity.id, title: title, details: details, startsAt: start, endsAt: end, location: location)
                        detail = nil; refreshID += 1
                    } catch { failure = error.localizedDescription; detail = nil }
                }
            } : nil, isPinnedPresentation: false)
        }
        .confirmationDialog("Is your day ready?", isPresented: $confirmReady, titleVisibility: .visible) {
            Button("My day is ready") {
                progress.ready = true; persist(); dismiss()
            }
            Button("Keep planning", role: .cancel) { }
        } message: {
            Text("Have you made time for the meals, workouts, work and other activities that matter to you? Empty hours are fine.")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("Design Your Day").font(.system(.title2, design: .rounded, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { showCalendar = true } label: { Image(systemName: "calendar").font(.title2).frame(width: 44, height: 44) }
                    .accessibilityLabel("Choose calendar day")
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2).frame(width: 44, height: 44) }
                    .accessibilityLabel("Close planner")
            }
            HStack {
                Text(Calendar.current.isDateInToday(day) ? "Today · \(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))" : day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if progress.ready { Label("Ready", systemImage: "checkmark.seal.fill").font(.caption.bold()).foregroundStyle(.green) }
            }
            let consideredHours = Set(hours).intersection(progress.reviewed.union(progress.skipped))
            let total = consideredHours.union(availableHours).count
            ProgressView(value: Double(consideredHours.count), total: Double(max(1, total))).tint(accent)
                .accessibilityLabel("\(consideredHours.count) of \(total) planning hours reviewed or skipped")
            Text(progress.ready ? "Your plan is ready — change it whenever you need." : "One hour at a time. Leave space for yourself.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(.horizontal, 18).padding(.bottom, 12)
    }

    private var timeline: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        // Extra scrollable space lets even the first and last hour align at 40%.
                        Color.clear.frame(height: geometry.size.height * 0.40)
                        let earlier = items.filter { item in hours.first.map { item.startsAt < $0 } ?? false }.filter { $0.status.isShownOnDailySchedule }
                        if !earlier.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Before 5 AM").font(.caption.bold())
                                ForEach(earlier.sorted { $0.startsAt < $1.startsAt }) { item in activityBubble(item) }
                            }.padding(.horizontal, 16).padding(.bottom, 12)
                        }
                        ForEach(hours, id: \.self) { hour in hourRow(hour) }
                        Color.clear.frame(height: geometry.size.height * 0.60)
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear { scroll(proxy, animated: false) }
                .onChange(of: focus) { _, _ in scroll(proxy, animated: true) }
                .onChange(of: geometry.size.height) { _, _ in scroll(proxy, animated: false) }
                .onChange(of: day) { _, _ in scroll(proxy, animated: false) }
            }
        }
    }
    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let target = focus ?? hours.first else { return }
        withAnimation(animated ? .easeInOut(duration: 0.35) : nil) {
            proxy.scrollTo(target, anchor: UnitPoint(x: 0.5, y: 0.40))
        }
    }

    // Offset from the hour marker is proportional to the start minute; closely
    // spaced activities stack rather than obscure one another. Duration is text,
    // not a block spanning rows, so each record belongs to its start hour only.
    private func hourRow(_ hour: Date) -> some View {
        let selected = focus == hour
        let activities = starts(in: hour)
        let offsets = bubbleOffsets(activities, hour: hour)
        let rowHeight = max(106, (offsets.last ?? 0) + 76)
        return VStack(spacing: 0) {
            Color.clear.frame(height: 1).id(hour)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 22).fill(selected ? accent.opacity(0.12) : .clear)
                Rectangle().fill(accent.opacity(0.27)).frame(width: 3).padding(.leading, 9)
                HStack(spacing: 8) {
                    Button {
                        guard canPlan(hour) else { return }
                        typing = false; focus = hour
                    } label: {
                        HStack(spacing: 4) {
                            Text(hour.formatted(.dateTime.hour(.defaultDigits(amPM: .abbreviated))))
                                .font(.system(size: selected ? 19 : 15, weight: .bold, design: .rounded))
                            if progress.reviewed.contains(hour) { Image(systemName: "checkmark.circle.fill").font(.caption) }
                            else if progress.skipped.contains(hour) { Image(systemName: "forward.end.fill").font(.caption2) }
                        }.padding(.horizontal, 10).frame(height: 38)
                            .background(selected ? accent : accent.opacity(0.15), in: UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 5, bottomTrailingRadius: 22, topTrailingRadius: 22))
                            .foregroundStyle(selected ? Color.white : ink)
                    }.buttonStyle(.plain).disabled(!canPlan(hour))
                    Rectangle().fill(accent.opacity(0.17)).frame(height: 1)
                    if selected { Text("PLAN").font(.caption2.bold()).foregroundStyle(accent) }
                }.padding(.trailing, 10)
                ForEach(Array(activities.enumerated()), id: \.element.id) { index, item in
                    activityBubble(item).padding(.leading, 82).padding(.trailing, 10)
                        .offset(y: offsets[index])
                }
            }
            .frame(height: rowHeight)
            .padding(.horizontal, 12)
        }
        .accessibilityElement(children: .contain)
    }
    private func bubbleOffsets(_ activities: [GoaliathScheduleActivity], hour: Date) -> [CGFloat] {
        var result: [CGFloat] = []
        for item in activities {
            let minutePosition = CGFloat(item.startsAt.timeIntervalSince(hour) / 3600) * 82
            let baseline = 44 + minutePosition
            result.append(max(baseline, result.last.map { $0 + 70 } ?? baseline))
        }
        return result
    }
    private func activityIcon(_ kind: TimelineCreationKind) -> String {
        switch kind {
        case .meal: return "fork.knife"
        case .workout: return "figure.run"
        case .task: return "checkmark.square"
        default: return "calendar.badge.clock"
        }
    }
    private func activityBubble(_ item: GoaliathScheduleActivity) -> some View {
        Button { detail = item } label: {
            HStack(spacing: 9) {
                Image(systemName: activityIcon(item.kind)).font(.subheadline.weight(.semibold))
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).font(.subheadline.weight(.bold)).lineLimit(1)
                    Text(item.startsAt.formatted(date: .omitted, time: .shortened) + (item.endsAt.map { " – " + $0.formatted(date: Calendar.current.isDate($0, inSameDayAs: item.startsAt) ? .omitted : .abbreviated, time: .shortened) } ?? ""))
                        .font(.caption).lineLimit(1)
                }
                Spacer(minLength: 0)
                if item.status == .completed { Image(systemName: "checkmark.circle.fill") }
                else { Image(systemName: "chevron.right").font(.caption2) }
            }.padding(9).frame(height: 58).frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(ink)
                .background(.white, in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(accent.opacity(0.2)))
        }.buttonStyle(.plain)
    }

    private var dock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let focus, canPlan(focus) {
                HStack {
                    Text("\(focus.formatted(date: .omitted, time: .shortened)) – \(GoaliathDayPlanningPolicy.end(of: focus).formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline.bold())
                    Spacer()
                    Text("Add something").font(.caption).foregroundStyle(.secondary)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions(for: focus)) { suggestion in
                            Button { open(title: suggestion.title, kind: suggestion.kind, minutes: suggestion.minutes) } label: {
                                Label(suggestion.title, systemImage: suggestion.icon).font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 10)
                                    .background(accent.opacity(0.10), in: Capsule())
                            }.buttonStyle(.plain).disabled(!canCompose)
                        }
                    }
                }
                HStack {
                    TextField("Enter activity title", text: $title)
                        .textFieldStyle(.plain).focused($typing).submitLabel(.go)
                        .onSubmit { if validTitle { open(title: title, kind: .activity, minutes: 30) } }
                    Button { open(title: title, kind: .activity, minutes: 30) } label: {
                        Image(systemName: "plus.circle.fill").font(.system(size: 30)).foregroundStyle(accent)
                    }.disabled(!canCompose || !validTitle).accessibilityLabel("Add custom activity")
                }.padding(10).background(background, in: RoundedRectangle(cornerRadius: 16))
                    .disabled(!canCompose)
                HStack(spacing: 10) {
                    Button { advance(skipped: true) } label: { Label("Skip hour", systemImage: "forward.end").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    Button { advance(skipped: false) } label: { Label("Hour planned", systemImage: "checkmark").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).tint(accent)
                }.disabled(!readyToWrite || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Text(isPastDay ? "This day is in the past." : "You're at the end of the planning hours. Tap an available hour to revisit it, or choose another day.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if !isPastDay {
                if progress.ready {
                    Button("Reopen planning") { progress.ready = false; persist(); focus = GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: now) ?? availableHours.first }
                        .font(.subheadline.bold()).frame(maxWidth: .infinity).disabled(!readyToWrite)
                } else {
                    Button { typing = false; confirmReady = true } label: {
                        Label("My day is ready", systemImage: "checkmark.seal.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
                    }.buttonStyle(.bordered).tint(.green)
                        .disabled(!readyToWrite || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(16).background(.regularMaterial)
    }
    private var validTitle: Bool { (2...240).contains(title.trimmingCharacters(in: .whitespacesAndNewlines).count) }
    private func suggestions(for hour: Date) -> [DesignDaySuggestion] {
        let h = Calendar.current.component(.hour, from: hour)
        let meal = h < 10 ? "Breakfast" : h < 15 ? "Lunch" : "Dinner"
        return [.init(title: meal, kind: .meal, minutes: 30, icon: "fork.knife"),
                .init(title: "Workout", kind: .workout, minutes: 45, icon: "figure.run"),
                .init(title: "Work", kind: .task, minutes: 60, icon: "briefcase"),
                .init(title: "Walk", kind: .activity, minutes: 20, icon: "figure.walk"),
                .init(title: "Rest", kind: .activity, minutes: 30, icon: "cup.and.saucer")]
    }
    private func open(title: String, kind: TimelineCreationKind, minutes: Int) {
        guard canCompose, let focus else { return }
        typing = false
        composer = .init(hour: focus, title: title.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, minutes: minutes)
    }
    private func advance(skipped: Bool) {
        guard let focus, canPlan(focus), readyToWrite else { return }
        if skipped { progress.skipped.insert(focus); progress.reviewed.remove(focus) }
        else { progress.reviewed.insert(focus); progress.skipped.remove(focus) }
        persist()
        self.focus = GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: Date(), after: focus)
            ?? GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: Date())
    }
    private func persist() {
        guard live.profile?.userId == viewer, !live.isPreviewMode else { return }
        GoaliathDayPlanningPolicy.save(progress, viewer: viewer, day: day)
        onProgressChanged()
    }
    private func resetDay() {
        now = Date(); title = ""; typing = false
        progress = GoaliathDayPlanningPolicy.load(viewer: viewer, day: day)
        focus = GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: now)
        items = []; loadedDay = nil; failure = nil
    }
    @MainActor private func reload(_ selectedDay: Date) async {
        do {
            let result = try await live.designDayActivities(day: selectedDay, expectedViewer: viewer)
            guard !_Concurrency.Task.isCancelled, selectedDay == day else { return }
            items = result; loadedDay = selectedDay; failure = nil
        } catch {
            guard !_Concurrency.Task.isCancelled, selectedDay == day else { return }
            failure = "Couldn't load your day. \(error.localizedDescription)"
        }
    }
}

private struct DesignDayActivityEditor: View {
    let draft: DesignDayDraft
    let onSave: (GoaliathComposerScheduleInput) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var kind: TimelineCreationKind
    @State private var start: Date
    @State private var end: Date
    @State private var saving = false
    @State private var requiresRefresh = false
    @State private var error: String?
    @State private var now = Date()
    private let ticker = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    init(draft: DesignDayDraft, onSave: @escaping (GoaliathComposerScheduleInput) async throws -> Void) {
        self.draft = draft; self.onSave = onSave
        let first = GoaliathDayPlanningPolicy.availableStarts(in: draft.hour, now: Date()).first ?? draft.hour
        _title = State(initialValue: draft.title); _kind = State(initialValue: draft.kind)
        _start = State(initialValue: first); _end = State(initialValue: first.addingTimeInterval(Double(draft.minutes) * 60))
    }
    private var starts: [Date] { GoaliathDayPlanningPolicy.availableStarts(in: draft.hour, now: now) }
    private var valid: Bool {
        (2...240).contains(title.trimmingCharacters(in: .whitespacesAndNewlines).count) && starts.contains(start) && end > start && !saving && !requiresRefresh
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Activity") {
                    TextField("Title", text: $title)
                    Picker("Type", selection: $kind) {
                        ForEach([TimelineCreationKind.activity, .meal, .workout, .task], id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section("When") {
                    if starts.isEmpty { Text("This hour has passed. Close and choose another hour.").foregroundStyle(.secondary) }
                    else {
                        Picker("Starts", selection: $start) {
                            ForEach(starts, id: \.self) { Text($0.formatted(date: .omitted, time: .shortened)).tag($0) }
                        }
                        DatePicker("Ends", selection: $end, in: start.addingTimeInterval(60)..., displayedComponents: [.date, .hourAndMinute])
                        Text("An activity is placed under its start hour, even if it ends later.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section { Label("Only visible to you", systemImage: "lock.fill") }
                if kind == .workout {
                    Section { Text("This schedules a personal workout; it does not book a live or partner Spotter class.").font(.caption) }
                }
                if let error { Section { Text(error).foregroundStyle(.red).font(.caption) } }
                Section {
                    Button(saving ? "Saving…" : "Schedule activity") { save() }
                        .frame(maxWidth: .infinity).disabled(!valid)
                }
            }
            .disabled(saving)
            .navigationTitle("Add activity").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) } }
            .onReceive(ticker) { now = $0; if !starts.contains(start), let first = starts.first, !saving { start = first } }
            .onChange(of: start) { old, new in end = new.addingTimeInterval(max(60, end.timeIntervalSince(old))) }
        }
        .interactiveDismissDisabled(saving)
    }
    private func save() {
        guard valid, start > Date() else { now = Date(); return }
        saving = true; error = nil
        let body = GoaliathComposerScheduleInput(kind: kind.rawValue, sourceId: nil, title: title.trimmingCharacters(in: .whitespacesAndNewlines), details: "", startsAt: start, endsAt: end, location: "", shareConfirmed: false, scope: "private", areaName: nil, image_urls: [], video_urls: [], gif_urls: [])
        _Concurrency.Task { @MainActor in
            defer { saving = false }
            do { try await onSave(body); dismiss() }
            catch {
                requiresRefresh = true
                self.error = "Couldn't confirm the save: \(error.localizedDescription). Close and refresh your day before retrying to avoid duplicates."
            }
        }
    }
}
