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
        #expect(hours.count == 19)
        #expect(hours.first == date(5))
        #expect(GoaliathDayPlanningPolicy.nextHour(in: hours, progress: .init(), now: date(4), calendar: c) == date(5))
        #expect(GoaliathDayPlanningPolicy.nextHour(in: hours, progress: .init(), now: date(14,49,21), calendar: c) == date(14))
        #expect(GoaliathDayPlanningPolicy.availableStarts(in: date(14), now: date(14,49,21), calendar: c).first == date(14,50))
        #expect(GoaliathDayPlanningPolicy.availableStarts(in: date(23), now: date(23,59,0), calendar: c).isEmpty)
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
}
