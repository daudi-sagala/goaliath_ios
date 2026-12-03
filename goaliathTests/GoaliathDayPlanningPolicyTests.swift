import Foundation
import Testing
@testable import goaliath

struct GoaliathDayPlanningPolicyTests {
    private func calendar() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }
    private func date(_ h: Int, _ m: Int = 0, _ s: Int = 0, day: Int = 3) -> Date {
        calendar().date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m, second: s))!
    }
    @Test func startBeforeFiveAndLateLaunch() {
        let c = calendar(), hours = GoaliathDayPlanningPolicy.hours(for: date(0), calendar: c)
        #expect(hours.count == 24)
        #expect(hours.first == date(0))
        #expect(hours.last == date(23))
        #expect(GoaliathDayPlanningPolicy.initialHour(in: hours, progress: .init(), now: date(4), calendar: c) == date(5))
        #expect(GoaliathDayPlanningPolicy.nextHour(in: hours, progress: .init(), now: date(14,49,21), calendar: c) == date(14))
        #expect(GoaliathDayPlanningPolicy.availableStarts(in: date(14), now: date(14,49,21), calendar: c).first == date(14,50))
        #expect(GoaliathDayPlanningPolicy.availableStarts(in: date(23), now: date(23,59,0), calendar: c).isEmpty)
    }
    @Test func midnightAndDaylightSaving() {
        let c = calendar(), hours = GoaliathDayPlanningPolicy.hours(for: date(0), calendar: c)
        #expect(GoaliathDayPlanningPolicy.availableStarts(in: hours[0], now: date(23, day: 2), calendar: c).first == date(0))
        let spring = c.date(from: DateComponents(year: 2026, month: 3, day: 8))!
        let fall = c.date(from: DateComponents(year: 2026, month: 11, day: 1))!
        let springHours = GoaliathDayPlanningPolicy.hours(for: spring, calendar: c)
        let fallHours = GoaliathDayPlanningPolicy.hours(for: fall, calendar: c)
        #expect(springHours.count == 23)
        #expect(fallHours.count == 25)
        #expect(fallHours.filter { c.component(.hour, from: $0) == 1 }.count == 2)
        #expect(Set(fallHours).count == 25)
    }
    @Test func startHourDoesNotDependOnDuration() {
        let c = calendar()
        #expect(GoaliathDayPlanningPolicy.containsStart(date(11,30), in: date(11), calendar: c))
        #expect(!GoaliathDayPlanningPolicy.containsStart(date(11,30), in: date(12), calendar: c))
        #expect(!GoaliathDayPlanningPolicy.containsStart(date(12), in: date(11), calendar: c))
    }
    @Test func nextHourSkipsReviewedAndSkipped() {
        let c = calendar(), hours = GoaliathDayPlanningPolicy.hours(for: date(0), calendar: c)
        let progress = GoaliathDayPlanningProgress(reviewed: [date(5)], skipped: [date(6)])
        #expect(GoaliathDayPlanningPolicy.nextHour(in: hours, progress: progress, now: date(4), calendar: c) == date(7))
    }
    @Test func persistenceIsPerAccountAndDate() throws {
        let suite = "design-day-tests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let progress = GoaliathDayPlanningProgress(reviewed: [date(5)], skipped: [date(6)], ready: true)
        GoaliathDayPlanningPolicy.save(progress, viewer: "a", day: date(0), defaults: defaults)
        #expect(GoaliathDayPlanningPolicy.load(viewer: "a", day: date(0), defaults: defaults) == progress)
        #expect(!GoaliathDayPlanningPolicy.load(viewer: "b", day: date(0), defaults: defaults).ready)
        #expect(!GoaliathDayPlanningPolicy.load(viewer: "a", day: date(0, day: 4), defaults: defaults).ready)
    }
    @Test func futurePromptPriorities() {
        let c = calendar()
        let today = date(0), tomorrow = date(0, day: 4)
        #expect(GoaliathDayPlanningPolicy.prompt(now: date(19), todayReady: false, tomorrowReady: false, calendar: c) == .init(day: today, pinned: true))
        #expect(GoaliathDayPlanningPolicy.prompt(now: date(17,59), todayReady: true, tomorrowReady: false, calendar: c) == .init(day: tomorrow, pinned: false))
        #expect(GoaliathDayPlanningPolicy.prompt(now: date(18), todayReady: true, tomorrowReady: false, calendar: c) == .init(day: tomorrow, pinned: true))
        #expect(GoaliathDayPlanningPolicy.prompt(now: date(23,59), todayReady: false, tomorrowReady: false, calendar: c) == .init(day: tomorrow, pinned: true))
        #expect(GoaliathDayPlanningPolicy.prompt(now: date(20), todayReady: true, tomorrowReady: true, calendar: c) == .init(day: today, pinned: false))
        #expect(GoaliathDayPlanningPolicy.prompt(now: date(8, day: 4), todayReady: true, tomorrowReady: false, calendar: c) == .init(day: date(0, day: 5), pinned: false))
    }
    @Test func futurePromptUsesCivilDateAcrossMonthBoundary() {
        let c = calendar()
        let now = c.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 20))!
        let next = c.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        #expect(GoaliathDayPlanningPolicy.prompt(now: now, todayReady: true, tomorrowReady: false, calendar: c) == .init(day: next, pinned: true))
    }
    @Test func catalogImagesDecodeOnBothOldAndNewAPI() throws {
        let decoder = JSONDecoder()
        let old = try decoder.decode(GoaliathActivityCatalogItem.self, from: Data(#"{"id":"a","title":"Lunch","description":""}"#.utf8))
        #expect(old.thumbnailURL == nil)
        let new = try decoder.decode(GoaliathActivityCatalogItem.self, from: Data(#"{"id":"a","title":"Lunch","description":"","imageUrls":["http://example.com/no.jpg","https://example.com/yes.jpg"]}"#.utf8))
        #expect(new.thumbnailURL?.absoluteString == "https://example.com/yes.jpg")
    }
}
