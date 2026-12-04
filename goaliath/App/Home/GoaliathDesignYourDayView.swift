import SwiftUI
import Combine

private struct DesignDaySuggestion: Identifiable {
    let title: String
    let kind: TimelineCreationKind
    let minutes: Int
    let icon: String
    var id: String { title }
}

private struct DesignDayHourSelection: Identifiable {
    let hour: Date
    var id: Date { hour }
}

/// Outline of the original sketch: a straight left rail flowing into a rounded hour tab.
private struct DesignDayHourTab: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.minX, y = rect.minY, w = rect.width, h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: x, y: y))
        path.addQuadCurve(to: CGPoint(x: x + 9, y: y + 5), control: CGPoint(x: x, y: y + 5))
        path.addLine(to: CGPoint(x: x + w - h / 2, y: y + 5))
        path.addQuadCurve(to: CGPoint(x: x + w, y: y + h / 2), control: CGPoint(x: x + w, y: y + 5))
        path.addQuadCurve(to: CGPoint(x: x + w - h / 2, y: y + h - 5), control: CGPoint(x: x + w, y: y + h - 5))
        path.addLine(to: CGPoint(x: x + 9, y: y + h - 5))
        path.addQuadCurve(to: CGPoint(x: x, y: y + h), control: CGPoint(x: x, y: y + h - 5))
        return path
    }
}

private struct DesignDayDraft: Identifiable {
    let id = UUID()
    let hour: Date
    let title: String
    let kind: TimelineCreationKind
    let minutes: Int
}

/// A guided planner. An hour being reviewed is not an activity being completed.
struct GoaliathDesignYourDayWheelView: View {
    let viewer: String
    var onProgressChanged: () -> Void = {}
    @EnvironmentObject private var live: GoaliathLiveStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var day: Date
    @State private var now = Date()
    @State private var focus: Date?
    @State private var progress = GoaliathDayPlanningProgress()
    @State private var items: [GoaliathScheduleActivity] = []
    @State private var loadedDay: Date?
    @State private var failure: String?
    @State private var refreshID = 0
    @State private var title = ""
    @State private var composer: DesignDayDraft?
    @State private var showCalendar: Bool
    @State private var confirmReady = false
    @State private var detail: GoaliathScheduleActivity?
    @State private var hourList: DesignDayHourSelection?
    @State private var pendingDetail: GoaliathScheduleActivity?
    @State private var wheelMoving = false
    @FocusState private var typing: Bool
    private let ticker = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
    private let ink = Color(red: 0.149, green: 0.231, blue: 0.333)
    private let accent = Color(red: 0.322, green: 0.435, blue: 0.647)
    private let background = Color(red: 0.929, green: 0.965, blue: 0.976)

    init(viewer: String, initialDay: Date = Date(), chooseDate: Bool = false, onProgressChanged: @escaping () -> Void = {}) {
        self.viewer = viewer; self.onProgressChanged = onProgressChanged
        _day = State(initialValue: Calendar.current.startOfDay(for: initialDay))
        _showCalendar = State(initialValue: chooseDate)
    }

    private var hours: [Date] { GoaliathDayPlanningPolicy.hours(for: day) }
    private var availableHours: [Date] { hours.filter { canPlan($0) } }
    private var readyToWrite: Bool { loadedDay == day && failure == nil && !live.isPreviewMode && live.profile?.userId == viewer }
    private var canCompose: Bool { readyToWrite && !wheelMoving && (focus.map { canPlan($0) } ?? false) }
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
        // Keep the wheel on the user's selection, including past hours.
        // Time still updates the composer validation without forcibly moving the wheel.
        .onReceive(ticker) { now = $0 }
        .task(id: queryKey) { await reload(day) }
        .onReceive(NotificationCenter.default.publisher(for: .goaliathRealtimeDidChange)) { _ in refreshID += 1 }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date(); refreshID += 1 }
        }
        .sheet(isPresented: $showCalendar) {
            VStack(spacing: 16) {
                HStack {
                    Text("Choose a day to plan").font(.title2.bold())
                    Spacer()
                    Button("Done") { showCalendar = false }.font(.headline)
                }
                DatePicker("Day", selection: Binding(get: { day }, set: { day = Calendar.current.startOfDay(for: $0) }), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                HStack {
                    Button("Today") { day = Calendar.current.startOfDay(for: Date()); showCalendar = false }
                    Button("Tomorrow") {
                        day = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
                        showCalendar = false
                    }
                }.buttonStyle(.bordered)
            }.padding(20).presentationDetents([.large])
        }
        .sheet(item: $composer, onDismiss: { loadedDay = nil; refreshID += 1 }) { draft in
            DesignDayActivityEditor(draft: draft, viewer: viewer) { input in
                let item = try await live.designDayCreate(input, expectedViewer: viewer)
                if Calendar.current.isDate(item.startsAt, inSameDayAs: day), !items.contains(where: { $0.id == item.id }) {
                    items.append(item)
                }
                title = ""
                refreshID += 1
            }
            .presentationDetents([.large])
        }
        .sheet(item: $hourList, onDismiss: {
            if let pendingDetail { detail = pendingDetail; self.pendingDetail = nil }
        }) { selection in
            NavigationStack {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(starts(in: selection.hour)) { item in
                            activityBubble(item) {
                                pendingDetail = item
                                hourList = nil
                            }
                        }
                    }.padding(18)
                }
                .background(background)
                .navigationTitle(hourLabel(selection.hour) + " activities")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { hourList = nil } } }
            }.presentationDetents([.medium, .large])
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

    // All rows use the same layout height. Perspective is applied after layout,
    // so the scroll targets never change size as the wheel moves or items load.
    private var timeline: some View {
        GeometryReader { geometry in
            let viewport = geometry.size.height
            let railAnchor = UnitPoint(x: 16.75 / max(1, geometry.size.width), y: 0.5)
            let rowHeight = min(140, max(88, viewport * 0.31))
            let inset = max(0, (viewport - rowHeight) / 2)
            ZStack(alignment: .leading) {
                // Continuous grid rail, at the same x coordinate for every hour.
                Rectangle().fill(accent.opacity(0.24))
                    .frame(width: 1.5).padding(.leading, 16)
                    .allowsHitTesting(false).accessibilityHidden(true)
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(hours, id: \.self) { hour in
                            hourRow(hour, height: rowHeight)
                                .frame(height: rowHeight)
                                .visualEffect { content, proxy in
                                    let y = proxy.frame(in: .named("designDayWheel")).midY
                                    let distance = min(1.0, abs(y - viewport / 2) / max(1, viewport / 2))
                                    let curve = distance * distance
                                    return content
                                        .scaleEffect(x: 1 - 0.13 * distance,
                                                     y: 1 - 0.44 * distance,
                                                     anchor: railAnchor)
                                        .opacity(Double(1 - 0.65 * curve - 0.13 * distance))
                                }
                                .id(hour)
                        }
                    }
                    .scrollTargetLayout()
                }
                .coordinateSpace(name: "designDayWheel")
                .contentMargins(.vertical, inset, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .never, anchor: .center))
                .scrollPosition(id: $focus, anchor: .center)
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
                .onScrollPhaseChange { _, phase in wheelMoving = phase != .idle }
                .accessibilityLabel("Hourly planning wheel")
                .accessibilityHint("Swipe to choose an hour. The middle row is selected.")
                .id(day)
            }
            .clipped()
        }
    }

    private func selectHour(_ hour: Date) {
        typing = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.30)) { focus = hour }
    }

    private func hourLabel(_ hour: Date) -> String {
        let value = Calendar.current.component(.hour, from: hour)
        return "\(value % 12 == 0 ? 12 : value % 12)\(value < 12 ? "am" : "pm")"
    }

    private func hourRow(_ hour: Date, height: CGFloat) -> some View {
        let selected = focus == hour
        let activities = starts(in: hour)
        let reviewed = progress.reviewed.contains(hour)
        let skipped = progress.skipped.contains(hour)
        let labelWidth: CGFloat = 76
        let markerHeight: CGFloat = 42
        let gridY: CGFloat = 21
        // Compact bubbles remain inside the fixed row; overflow opens a full list.
        let bubbleHeight: CGFloat = 30
        let spacing: CGFloat = 4
        let top: CGFloat = 31
        let bottom = max(top, height - bubbleHeight - 5)
        let capacity = max(1, Int((height - top - 5 + spacing) / (bubbleHeight + spacing)))
        let overflow = activities.count > capacity
        let shown = Array(activities.prefix(overflow ? max(0, capacity - 1) : capacity))
        let offsets = compactBubbleOffsets(shown, hour: hour, top: top, bottom: bottom,
                                           step: bubbleHeight + spacing, reserve: overflow ? 1 : 0)
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 19)
                .fill(selected ? accent.opacity(0.10) : .clear)
                .padding(.leading, 3)
                .contentShape(Rectangle())
                .onTapGesture { selectHour(hour) }
            // Fixed-width label column and a horizontal grid rule independent of label text.
            GeometryReader { grid in
                Path { path in
                    path.move(to: CGPoint(x: labelWidth + 5, y: gridY))
                    path.addLine(to: CGPoint(x: max(labelWidth + 5, grid.size.width - 5), y: gridY))
                }.stroke(accent.opacity(selected ? 0.40 : 0.20), style: StrokeStyle(lineWidth: 1, dash: [4, 5]))
            }.allowsHitTesting(false).accessibilityHidden(true)
            Button { selectHour(hour) } label: {
                ZStack(alignment: .leading) {
                    DesignDayHourTab().fill(selected ? accent : background)
                    DesignDayHourTab().stroke(accent.opacity(selected ? 1 : 0.45), lineWidth: selected ? 1.7 : 1.4)
                    HStack(spacing: 2) {
                        Text(hourLabel(hour))
                            .font(.system(size: selected ? 19 : 16, weight: .bold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.75)
                        if reviewed { Image(systemName: "checkmark.circle.fill").font(.system(size: 9)) }
                        else if skipped { Image(systemName: "forward.end.fill").font(.system(size: 9)) }
                    }.padding(.leading, 7).padding(.trailing, 9)
                        .foregroundStyle(selected ? Color.white : ink)
                }.frame(width: labelWidth, height: markerHeight)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityLabel(hour.formatted(date: .omitted, time: .shortened) + (reviewed ? ", planned" : skipped ? ", skipped" : ""))
                .accessibilityAddTraits(selected ? .isSelected : [])
            if selected {
                Text(canPlan(hour) ? "PLAN" : "VIEW")
                    .font(.caption2.bold()).foregroundStyle(accent)
                    .padding(.horizontal, 5).background(background, in: Capsule())
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 13).padding(.trailing, 8)
                    .accessibilityHidden(true)
            }
            // Repeated 1 AM on a fall-back day gets an explicit zone indicator.
            if hours.filter({ Calendar.current.component(.hour, from: $0) == Calendar.current.component(.hour, from: hour) }).count > 1 {
                Text(TimeZone.current.abbreviation(for: hour) ?? "")
                    .font(.system(size: 9, weight: .medium)).foregroundStyle(ink)
                    .padding(.leading, 7).padding(.top, markerHeight)
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                compactActivityBubble(item)
                    .padding(.leading, labelWidth + 8).padding(.trailing, 7)
                    .offset(y: offsets[index])
            }
            if overflow {
                Button {
                    hourList = .init(hour: hour)
                } label: {
                    Label("+\(activities.count - shown.count) more", systemImage: "ellipsis.circle")
                        .font(.caption.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 9).frame(height: bubbleHeight)
                        .background(.white, in: Capsule())
                        .overlay(Capsule().strokeBorder(accent.opacity(0.22)))
                }.buttonStyle(.plain)
                    .padding(.leading, labelWidth + 8).padding(.trailing, 7)
                    .offset(y: bottom)
                    .accessibilityLabel("Show all \(activities.count) activities")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.leading, 16).padding(.trailing, 12)
        .accessibilityElement(children: .contain)
    }

    // Preserve minute-proportional positions where possible, then shift adjacent
    // bubbles to avoid collisions. Reserve the final slot for an overflow button.
    private func compactBubbleOffsets(_ activities: [GoaliathScheduleActivity], hour: Date,
                                      top: CGFloat, bottom: CGFloat, step: CGFloat, reserve: Int) -> [CGFloat] {
        var offsets: [CGFloat] = []
        for (index, item) in activities.enumerated() {
            let fraction = min(1, max(0, CGFloat(item.startsAt.timeIntervalSince(hour) / 3600)))
            let natural = top + fraction * (bottom - top)
            let lower = offsets.last.map { $0 + step } ?? top
            let upper = bottom - CGFloat(activities.count - index - 1 + reserve) * step
            offsets.append(max(lower, min(natural, upper)))
        }
        return offsets
    }

    private func compactActivityBubble(_ item: GoaliathScheduleActivity) -> some View {
        Button { detail = item } label: {
            HStack(spacing: 6) {
                Image(systemName: activityIcon(item.kind)).font(.caption2.weight(.semibold))
                Text(item.title).font(.caption.weight(.bold)).lineLimit(1)
                Spacer(minLength: 2)
                Text(item.startsAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2.monospacedDigit()).lineLimit(1)
                if item.status == .completed { Image(systemName: "checkmark.circle.fill").font(.caption2) }
            }.padding(.horizontal, 9).frame(height: 30)
                .foregroundStyle(ink)
                .background(.white, in: Capsule())
                .overlay(Capsule().strokeBorder(accent.opacity(0.20)))
        }.buttonStyle(.plain)
            .accessibilityLabel(item.title + ", " + item.startsAt.formatted(date: .omitted, time: .shortened)
                                + (item.endsAt.map { " to " + $0.formatted(date: .omitted, time: .shortened) } ?? ""))
            .accessibilityHint("Opens activity details")
    }
    private func activityIcon(_ kind: TimelineCreationKind) -> String {
        switch kind {
        case .meal: return "fork.knife"
        case .workout: return "figure.run"
        case .task: return "checkmark.square"
        default: return "calendar.badge.clock"
        }
    }
    private func activityBubble(_ item: GoaliathScheduleActivity, action: @escaping () -> Void) -> some View {
        Button(action: action) {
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
            if let focus = focus ?? hours.first {
                HStack {
                    Text("\(focus.formatted(date: .omitted, time: .shortened)) – \(GoaliathDayPlanningPolicy.end(of: focus).formatted(date: .omitted, time: .shortened))")
                        .font(.subheadline.bold())
                    Spacer()
                    Text(canPlan(focus) ? "Add something" : "Past hour · view only").font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
                }.disabled(!canCompose || !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if !isPastDay {
                if progress.ready {
                    Button("Reopen planning") { progress.ready = false; persist(); if let hour = GoaliathDayPlanningPolicy.initialHour(in: hours, progress: progress, now: now) { selectHour(hour) } }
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
        if h < 5 || h >= 22 {
            return [.init(title: "Meal", kind: .meal, minutes: 30, icon: "fork.knife"),
                    .init(title: "Workout", kind: .workout, minutes: 45, icon: "figure.run"),
                    .init(title: "Task", kind: .task, minutes: 30, icon: "checkmark.square"),
                    .init(title: "Sleep", kind: .activity, minutes: 60, icon: "moon.stars"),
                    .init(title: "Rest", kind: .activity, minutes: 30, icon: "cup.and.saucer")]
        }
        let meal = h < 10 ? "Breakfast" : h < 15 ? "Lunch" : "Dinner"
        return [.init(title: meal, kind: .meal, minutes: 30, icon: "fork.knife"),
                .init(title: "Workout", kind: .workout, minutes: 45, icon: "figure.run"),
                .init(title: "Task", kind: .task, minutes: 30, icon: "checkmark.square"),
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
        guard let focus, canPlan(focus), canCompose else { return }
        if skipped { progress.skipped.insert(focus); progress.reviewed.remove(focus) }
        else { progress.reviewed.insert(focus); progress.skipped.remove(focus) }
        persist()
        if let next = GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: Date(), after: focus)
            ?? GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: Date()) {
            selectHour(next)
        }
    }
    private func persist() {
        guard live.profile?.userId == viewer, !live.isPreviewMode else { return }
        GoaliathDayPlanningPolicy.save(progress, viewer: viewer, day: day)
        onProgressChanged()
    }
    private func resetDay() {
        now = Date(); title = ""; typing = false
        progress = GoaliathDayPlanningPolicy.load(viewer: viewer, day: day)
        wheelMoving = false
        focus = GoaliathDayPlanningPolicy.initialHour(in: hours, progress: progress, now: now)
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
    let viewer: String
    let onSave: (GoaliathComposerScheduleInput) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var live: GoaliathLiveStore
    @State private var title: String
    @State private var notes = ""
    @State private var browse = false
    @State private var catalogExpanded = true
    @State private var search = ""
    @State private var catalog: [GoaliathActivityCatalogItem] = []
    @State private var chosen: GoaliathActivityCatalogItem?
    @State private var catalogLoading = false
    @State private var catalogError: String?
    @State private var catalogRetry = 0
    @State private var kind: TimelineCreationKind
    @State private var start: Date
    @State private var end: Date
    @State private var saving = false
    @State private var requiresRefresh = false
    @State private var error: String?
    @State private var now = Date()
    private let ticker = Timer.publish(every: 5, on: .main, in: .common).autoconnect()

    init(draft: DesignDayDraft, viewer: String, onSave: @escaping (GoaliathComposerScheduleInput) async throws -> Void) {
        self.draft = draft; self.viewer = viewer; self.onSave = onSave
        let first = GoaliathDayPlanningPolicy.availableStarts(in: draft.hour, now: Date()).first ?? draft.hour
        _title = State(initialValue: draft.title); _kind = State(initialValue: draft.kind)
        _start = State(initialValue: first); _end = State(initialValue: first.addingTimeInterval(Double(draft.minutes) * 60))
    }
    private var starts: [Date] { GoaliathDayPlanningPolicy.availableStarts(in: draft.hour, now: now) }
    private var supportsCatalog: Bool { [.meal, .workout, .task].contains(kind) }
    private var catalogKey: String { "\(viewer)|\(kind.rawValue)|\(browse)|\(search)|\(catalogRetry)" }
    private var valid: Bool {
        (!supportsCatalog || !browse || chosen != nil) && live.profile?.userId == viewer && !live.isPreviewMode &&
        (2...240).contains(title.trimmingCharacters(in: .whitespacesAndNewlines).count) && starts.contains(start) && end > start && !saving && !requiresRefresh
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Activity type") {
                    Picker("Type", selection: $kind) {
                        ForEach([TimelineCreationKind.activity, .meal, .workout, .task], id: \.self) { Text($0.title).tag($0) }
                    }
                    if supportsCatalog {
                        Picker("Source", selection: $browse) {
                            Text("Specify my own").tag(false)
                            Text("Browse suggestions").tag(true)
                        }.pickerStyle(.segmented)
                    }
                }
                if supportsCatalog && browse { catalogSection }
                Section("Activity details") {
                    TextField("Title", text: $title)
                    TextField("Notes (optional)", text: $notes, axis: .vertical).lineLimit(2...4)
                }.disabled(supportsCatalog && browse && chosen == nil)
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
            .task(id: catalogKey) { await loadCatalog() }
            .onChange(of: kind) { _, new in
                chosen = nil; catalogExpanded = true; search = ""; catalog = []; catalogError = nil
                title = new == draft.kind ? draft.title : new.title
                notes = ""
                if !supportsCatalog { browse = false }
            }
            .onChange(of: browse) { _, new in
                chosen = nil; catalogExpanded = true; search = ""; catalog = []; catalogError = nil
                if !new { title = kind == draft.kind ? draft.title : kind.title; notes = "" }
            }
            .onReceive(ticker) { now = $0; if !starts.contains(start), let first = starts.first, !saving { start = first } }
            .onChange(of: start) { old, new in end = new.addingTimeInterval(max(60, end.timeIntervalSince(old))) }
        }
        .interactiveDismissDisabled(saving)
    }
    private var catalogSection: some View {
        Section("Browse \(kind.title.lowercased()) suggestions") {
            if let chosen {
                HStack(spacing: 10) {
                    GoaliathDesignDayCatalogPhoto(item: chosen).frame(width: 58, height: 48)
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                    VStack(alignment: .leading, spacing: 3) {
                        Label("Selected", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                        Text(chosen.title).font(.subheadline.weight(.semibold))
                    }
                    Spacer()
                    Button(catalogExpanded ? "Hide list" : "Change") { catalogExpanded.toggle() }
                        .buttonStyle(.borderless).font(.caption.weight(.semibold))
                }
                Text("You can personalize the title and notes below.").font(.caption).foregroundStyle(.secondary)
            }
            if catalogExpanded {
                TextField("Search by name", text: $search)
                if catalogLoading { ProgressView("Loading suggestions…") }
                else if let catalogError {
                    Text(catalogError).font(.caption).foregroundStyle(.red)
                    Button("Try again") { catalogRetry += 1 }
                } else if catalog.isEmpty {
                    Text("No matching suggestions. Specify your own activity instead.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(catalog) { item in
                    Button {
                        chosen = item; title = String(item.title.prefix(240)); notes = String(item.description.prefix(4000)); error = nil
                        catalogExpanded = false
                    } label: {
                        HStack(spacing: 10) {
                            GoaliathDesignDayCatalogPhoto(item: item).frame(width: 66, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                if !item.description.isEmpty { Text(item.description).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                            }
                            Spacer(minLength: 2)
                            Image(systemName: chosen?.id == item.id ? "checkmark.circle.fill" : "plus.circle")
                                .foregroundStyle(chosen?.id == item.id ? Color.green : Color.accentColor)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    @MainActor private func loadCatalog() async {
        guard supportsCatalog, browse, live.profile?.userId == viewer, !live.isPreviewMode else { return }
        let key = catalogKey, requestedKind = kind.rawValue, term = String(search.prefix(120))
        catalogLoading = true; catalogError = nil; catalog = []
        defer { if catalogKey == key { catalogLoading = false } }
        do {
            try await _Concurrency.Task.sleep(for: .milliseconds(250))
            let result = try await live.composerActivities(kind: requestedKind, search: term)
            guard !_Concurrency.Task.isCancelled, catalogKey == key, live.profile?.userId == viewer else { return }
            catalog = result
        } catch {
            guard !_Concurrency.Task.isCancelled, catalogKey == key, live.profile?.userId == viewer else { return }
            catalogError = error.localizedDescription
        }
    }
    private func save() {
        guard valid, start > Date() else { now = Date(); return }
        saving = true; error = nil
        let body = GoaliathComposerScheduleInput(kind: kind.rawValue, sourceId: supportsCatalog && browse ? chosen?.id : nil, title: title.trimmingCharacters(in: .whitespacesAndNewlines), details: String(notes.prefix(4000)), startsAt: start, endsAt: end, location: "", shareConfirmed: false, scope: "private", areaName: nil, image_urls: [], video_urls: [], gif_urls: [])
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
