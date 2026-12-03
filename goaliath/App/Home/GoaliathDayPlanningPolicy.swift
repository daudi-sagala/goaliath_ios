import Foundation

/// Planning progress is deliberately separate from activity execution status.
struct GoaliathDayPlanningProgress: Codable, Equatable {
    var reviewed: Set<Date> = []
    var skipped: Set<Date> = []
    var ready = false
}

enum GoaliathDayPlanningPolicy {
    static func hours(for day: Date, calendar: Calendar = .current) -> [Date] {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        var hours: [Date] = []
        var hour = interval.start
        while hour < interval.end {
            hours.append(hour)
            guard let next = calendar.date(byAdding: .hour, value: 1, to: hour), next > hour else { break }
            hour = next
        }
        return hours
    }

    static func end(of hour: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .hour, value: 1, to: hour) ?? hour.addingTimeInterval(3600)
    }

    static func containsStart(_ start: Date, in hour: Date, calendar: Calendar = .current) -> Bool {
        start >= hour && start < end(of: hour, calendar: calendar)
    }

    // Minute precision; exclude starts at or before now, including the current minute.
    static func availableStarts(in hour: Date, now: Date, calendar: Calendar = .current) -> [Date] {
        let upper = end(of: hour, calendar: calendar)
        return (0..<60).compactMap { minute in
            guard let start = calendar.date(byAdding: .minute, value: minute, to: hour),
                  start > now, start < upper else { return nil }
            return start
        }
    }

    static func nextHour(in hours: [Date], progress: GoaliathDayPlanningProgress,
                         now: Date, after: Date? = nil, calendar: Calendar = .current) -> Date? {
        hours.first { hour in
            (after.map { hour > $0 } ?? true) && !progress.reviewed.contains(hour) &&
            !progress.skipped.contains(hour) && !availableStarts(in: hour, now: now, calendar: calendar).isEmpty
        }
    }

    /// Prefer the original 5 AM guided starting point, without hiding earlier hours.
    /// Every real local hour remains selectable, including midnight and DST repeats.
    static func initialHour(in hours: [Date], progress: GoaliathDayPlanningProgress,
                            now: Date, calendar: Calendar = .current) -> Date? {
        let daytime = hours.filter { calendar.component(.hour, from: $0) >= 5 }
        return nextHour(in: daytime, progress: progress, now: now, calendar: calendar)
            ?? nextHour(in: hours, progress: progress, now: now, calendar: calendar)
            ?? daytime.first { !availableStarts(in: $0, now: now, calendar: calendar).isEmpty }
            ?? hours.first { !availableStarts(in: $0, now: now, calendar: calendar).isEmpty }
            ?? (hours.first.map { calendar.isDate($0, inSameDayAs: now) } == true ? hours.last : daytime.first ?? hours.first)
    }

    static func key(viewer: String, day: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.era, .year, .month, .day], from: day)
        return "goaliath.designDay.v1.\(viewer).\(calendar.identifier).\(parts.era ?? 0).\(parts.year ?? 0).\(parts.month ?? 0).\(parts.day ?? 0)"
    }

    static func load(viewer: String, day: Date, defaults: UserDefaults = .standard) -> GoaliathDayPlanningProgress {
        guard let data = defaults.data(forKey: key(viewer: viewer, day: day)),
              let value = try? JSONDecoder().decode(GoaliathDayPlanningProgress.self, from: data) else { return .init() }
        return value
    }

    static func save(_ progress: GoaliathDayPlanningProgress, viewer: String, day: Date,
                     defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(progress) {
            defaults.set(data, forKey: key(viewer: viewer, day: day))
        }
    }

    struct Prompt: Equatable {
        let day: Date
        let pinned: Bool
    }

    /// Today has priority. Once it is ready (or has no remaining start times),
    /// offer tomorrow as a rotating card; pin it in the evening from 6 PM.
    /// Planning tomorrow never marks today ready, or vice versa.
    static func prompt(now: Date, todayReady: Bool, tomorrowReady: Bool,
                       calendar: Calendar = .current) -> Prompt {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let hasRemainingTime = hours(for: today, calendar: calendar).contains {
            !availableStarts(in: $0, now: now, calendar: calendar).isEmpty
        }
        if !todayReady && hasRemainingTime { return Prompt(day: today, pinned: true) }
        if !tomorrowReady && tomorrow > today {
            return Prompt(day: tomorrow, pinned: !hasRemainingTime || calendar.component(.hour, from: now) >= 18)
        }
        return Prompt(day: today, pinned: false)
    }
    static func prompt(viewer: String, now: Date, defaults: UserDefaults = .standard) -> Prompt {
        let today = Calendar.current.startOfDay(for: now)
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
        guard !viewer.isEmpty else { return Prompt(day: today, pinned: false) }
        return prompt(now: now, todayReady: load(viewer: viewer, day: today, defaults: defaults).ready,
                      tomorrowReady: load(viewer: viewer, day: tomorrow, defaults: defaults).ready)
    }
    static func isDue(viewer: String, now: Date, defaults: UserDefaults = .standard) -> Bool {
        prompt(viewer: viewer, now: now, defaults: defaults).pinned
    }
}
