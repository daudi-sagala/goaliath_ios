import Foundation

enum GoaliathDayStyle: String, CaseIterable, Codable, Identifiable {
    case balanced, productive, active, relaxed, social, surprise
    var id: String { rawValue }
    var title: String { self == .surprise ? "Surprise me" : rawValue.capitalized }
    var icon: String {
        switch self {
        case .balanced: return "scale.3d"
        case .productive: return "bolt.fill"
        case .active: return "figure.run"
        case .relaxed: return "cup.and.saucer"
        case .social: return "person.2"
        case .surprise: return "sparkles"
        }
    }
}

/// A proposed item is not a timeline record until the member confirms it.
/// Persist canonical source IDs, never expiring image links or credentials.
struct GoaliathDayProposal: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: TimelineCreationKind
    var title: String
    var details = ""
    var slot: String
    var startsAt: Date
    var endsAt: Date
    var sourceId: String? = nil
    var reason = "Suggested for you"
    var minutes: Int { max(1, Int((endsAt.timeIntervalSince(startsAt)/60).rounded())) }
    mutating func choose(_ item: GoaliathActivityCatalogItem) {
        sourceId = item.id; title = item.title; details = item.description
        reason = "Catalog suggestion"
    }
    mutating func reserve() {
        sourceId = nil; title = slot; details = ""; reason = "Decide later"
    }
}

struct GoaliathDayOccupied: Equatable {
    var kind: TimelineCreationKind
    var startsAt: Date
    var endsAt: Date
}

struct GoaliathDayRoutineEntry: Codable, Equatable {
    var kind: TimelineCreationKind
    var title: String
    var details: String
    var slot: String
    var minuteOfDay: Int
    var duration: Int
    var sourceId: String?
}

struct GoaliathDayPlanBatch: Codable {
    let from: Date
    let to: Date
    let items: [GoaliathDayProposal]
}

struct GoaliathDayDraftState: Codable {
    var proposals: [GoaliathDayProposal]
    var style: GoaliathDayStyle
    var pending: GoaliathDayPlanBatch?
}

/// Deterministic, local-first recommendations. No network, AI or calendar permission needed.
enum GoaliathDayRecommendationEngine {
    static let catalogKinds: [TimelineCreationKind] = [.meal, .workout, .task]
    static func overlaps(_ start: Date, _ end: Date, _ otherStart: Date, _ otherEnd: Date) -> Bool {
        start < otherEnd && otherStart < end
    }
    static func fits(_ proposal: GoaliathDayProposal, day: Date, now: Date,
                     occupied: [GoaliathDayOccupied], drafts: [GoaliathDayProposal], calendar: Calendar = .current) -> Bool {
        guard let interval = calendar.dateInterval(of: .day, for: day),
              proposal.startsAt > now, proposal.startsAt >= interval.start,
              proposal.endsAt > proposal.startsAt, proposal.endsAt <= interval.end,
              (2...240).contains(proposal.title.trimmingCharacters(in: .whitespacesAndNewlines).count),
              proposal.details.count <= 4000 else { return false }
        return !occupied.contains { overlaps(proposal.startsAt, proposal.endsAt, $0.startsAt, $0.endsAt) }
            && !drafts.contains { $0.id != proposal.id && overlaps(proposal.startsAt, proposal.endsAt, $0.startsAt, $0.endsAt) }
    }
    static func localTime(_ minute: Int, day: Date, calendar: Calendar) -> Date? {
        guard (0..<1440).contains(minute) else { return nil }
        var components = calendar.dateComponents([.era,.year,.month,.day], from: day)
        components.hour = minute / 60; components.minute = minute % 60; components.second = 0
        guard let date = calendar.date(from: components), calendar.isDate(date, inSameDayAs: day),
              calendar.component(.hour, from: date) == minute / 60,
              calendar.component(.minute, from: date) == minute % 60 else { return nil }
        return date
    }
    static func ranked(_ items: [GoaliathActivityCatalogItem], favorites: Set<String>, goals: [String]) -> [GoaliathActivityCatalogItem] {
        let words = Set(goals.flatMap { $0.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init) }.filter { $0.count >= 4 })
        func score(_ item: GoaliathActivityCatalogItem) -> Int {
            let text = (item.title + " " + item.description).lowercased()
            return (favorites.contains(item.id) ? 20 : 0) + words.filter { text.contains($0) }.count * 3 + (item.thumbnailURL == nil ? 0 : 1)
        }
        return items.sorted { let a = score($0), b = score($1); return a == b ? $0.id < $1.id : a > b }
    }
    static func suggest(day: Date, now: Date, style: GoaliathDayStyle, occupied: [GoaliathDayOccupied],
                        catalog: [String: [GoaliathActivityCatalogItem]], favorites: Set<String> = [], goals: [String] = [],
                        calendar: Calendar = .current) -> [GoaliathDayProposal] {
        // Time windows avoid moving breakfast to the afternoon. Work is never invented.
        typealias Slot = (title: String, kind: TimelineCreationKind, minute: Int, latest: Int, length: Int)
        var slots: [Slot] = [("Breakfast",.meal,420,570,30),("Lunch",.meal,750,870,30),("Dinner",.meal,1140,1260,45)]
        switch style {
        case .balanced: slots += [("Workout",.workout,1020,1140,30),("Personal task",.task,930,1080,20)]
        case .productive: slots += [("Focus time",.task,540,690,45),("Personal task",.task,900,1050,30)]
        case .active: slots += [("Workout",.workout,1020,1140,45),("Walk",.activity,960,1080,20)]
        case .relaxed: slots += [("Rest",.activity,960,1080,30)]
        case .social: slots += [("Connect with someone",.activity,1050,1170,30)]
        case .surprise: slots += [("Workout",.workout,990,1140,30),("Try something new",.task,900,1050,20)]
        }
        var result: [GoaliathDayProposal] = [], used = Set<String>()
        for slot in slots.sorted(by: { $0.minute < $1.minute }) {
            guard let preferred = localTime(slot.minute, day: day, calendar: calendar),
                  let latest = localTime(slot.latest, day: day, calendar: calendar) else { continue }
            // Preserve an existing activity of the same category in this time window.
            if occupied.contains(where: { $0.kind == slot.kind && overlaps(preferred,latest.addingTimeInterval(Double(slot.length*60)),$0.startsAt,$0.endsAt) }) { continue }
            let options = ranked(catalog[slot.kind.rawValue] ?? [], favorites: favorites, goals: goals)
            // Breakfast defaults to a reservation unless a clearly named breakfast is available.
            let suitable = options.filter { !used.contains($0.id) && (slot.title != "Breakfast" || $0.title.localizedCaseInsensitiveContains("breakfast")) }
            let selected = (slot.kind == .meal || slot.kind == .workout || slot.title == "Personal task" || slot.title == "Try something new") ? suitable.first : nil
            let duration = selected?.durationMinutes.flatMap { (1...240).contains($0) ? $0 : nil } ?? slot.length
            for minute in stride(from: slot.minute, through: slot.latest, by: 15) {
                guard let start = localTime(minute, day: day, calendar: calendar) else { continue }
                var candidate = GoaliathDayProposal(kind: slot.kind,title: slot.title,slot: slot.title,startsAt: start,endsAt: start.addingTimeInterval(Double(duration*60)),reason: "Decide later")
                if let selected { candidate.choose(selected) }
                if fits(candidate,day:day,now:now,occupied:occupied,drafts:result,calendar:calendar) {
                    result.append(candidate); if let selected { used.insert(selected.id) }; break
                }
            }
        }
        return result.sorted { $0.startsAt < $1.startsAt }
    }
    static func reuse(_ routine: [GoaliathDayRoutineEntry], day: Date, now: Date, occupied: [GoaliathDayOccupied],
                      catalog: [String:[GoaliathActivityCatalogItem]], calendar: Calendar = .current) -> [GoaliathDayProposal] {
        var result: [GoaliathDayProposal] = []
        for entry in routine.prefix(30) {
            guard let start = localTime(entry.minuteOfDay,day:day,calendar:calendar) else { continue }
            var p = GoaliathDayProposal(kind:entry.kind,title:entry.title,details:entry.details,slot:entry.slot,startsAt:start,endsAt:start.addingTimeInterval(Double(entry.duration*60)),sourceId:entry.sourceId,reason:"Your routine")
            if let source = entry.sourceId {
                if let item = catalog[entry.kind.rawValue]?.first(where: { $0.id == source }) { p.choose(item); p.reason = "Your routine" }
                else { p.reserve(); p.reason = "Original suggestion unavailable" }
            }
            if fits(p,day:day,now:now,occupied:occupied,drafts:result,calendar:calendar) { result.append(p) }
        }
        return result.sorted { $0.startsAt < $1.startsAt }
    }
    static func entry(_ p: GoaliathDayProposal, calendar: Calendar = .current) -> GoaliathDayRoutineEntry {
        .init(kind:p.kind,title:p.title,details:p.details,slot:p.slot,minuteOfDay:calendar.component(.hour,from:p.startsAt)*60+calendar.component(.minute,from:p.startsAt),duration:p.minutes,sourceId:p.sourceId)
    }
}

enum GoaliathDayLocalStore {
    static func draftKey(_ viewer: String,_ day: Date) -> String { GoaliathDayPlanningPolicy.key(viewer:viewer,day:day)+".proposal.v4" }
    static func routineKey(_ viewer: String,_ day: Date) -> String { "goaliath.dayRoutine.v4.\(viewer).\(Calendar.current.component(.weekday,from:day))" }
    static func favoriteKey(_ viewer: String) -> String { "goaliath.dayFavorites.v4.\(viewer)" }
    static func read<T: Decodable>(_ type: T.Type,key: String) -> T? { UserDefaults.standard.data(forKey:key).flatMap { try? JSONDecoder().decode(type,from:$0) } }
    static func write<T: Encodable>(_ value: T,key: String) { if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data,forKey:key) } }
}
