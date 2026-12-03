import Foundation

/// Planning progress is deliberately separate from activity execution status.
struct GoaliathDayPlanningProgress: Codable, Equatable {
    var reviewed: Set<Date> = []
    var skipped: Set<Date> = []
    var ready = false
}

enum GoaliathDayPlanningPolicy {
    static func hours(for day: Date, calendar: Calendar = .current) -> [Date] {
        guard let interval = calendar.dateInterval(of: .day, for: day),
              let first = calendar.date(bySettingHour: 5, minute: 0, second: 0, of: interval.start) else { return [] }
        var hours: [Date] = []
        var hour = first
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

    static func isDue(viewer: String, now: Date, defaults: UserDefaults = .standard) -> Bool {
        !viewer.isEmpty && !load(viewer: viewer, day: now, defaults: defaults).ready &&
        hours(for: now).contains { !availableStarts(in: $0, now: now).isEmpty }
    }
}
