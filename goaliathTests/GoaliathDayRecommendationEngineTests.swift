import Foundation
import Testing
@testable import goaliath

struct GoaliathDayRecommendationEngineTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier:"America/New_York")!; return c
    }
    private func date(_ h: Int, _ m: Int = 0, day: Int = 4) -> Date {
        calendar.date(from:DateComponents(year:2026,month:12,day:day,hour:h,minute:m))!
    }
    private var catalog: [String:[GoaliathActivityCatalogItem]] {
        ["meal":[.init(id:"breakfast",title:"Breakfast oats",description:"Oats",durationMinutes:15),.init(id:"lunch",title:"Chicken bowl",description:"Lunch",durationMinutes:30),.init(id:"dinner",title:"Salmon",description:"Dinner",durationMinutes:40)],"workout":[.init(id:"workout",title:"Strength training",description:"Fitness",durationMinutes:35)],"task":[.init(id:"task",title:"Read a book",description:"Learning",durationMinutes:20)]]
    }
    @Test func populatedDayNoNetworkOrWrites() {
        let proposals = GoaliathDayRecommendationEngine.suggest(day:date(0),now:date(19,day:3),style:.balanced,occupied:[],catalog:catalog,calendar:calendar)
        #expect(proposals.count == 5)
        #expect(proposals.contains { $0.sourceId == "workout" && $0.minutes == 35 })
        #expect(proposals.allSatisfy { GoaliathDayRecommendationEngine.fits($0,day:date(0),now:date(19,day:3),occupied:[],drafts:proposals,calendar:calendar) })
        #expect(Set(proposals.compactMap(\.sourceId)).count == proposals.compactMap(\.sourceId).count)
    }
    @Test func preservesWorkAndExistingMeals() {
        let occupied = [GoaliathDayOccupied(kind:.task,startsAt:date(9),endsAt:date(17)),.init(kind:.meal,startsAt:date(7),endsAt:date(7,30))]
        let p = GoaliathDayRecommendationEngine.suggest(day:date(0),now:date(19,day:3),style:.balanced,occupied:occupied,catalog:catalog,calendar:calendar)
        #expect(!p.contains { $0.slot == "Breakfast" || $0.slot == "Lunch" })
        #expect(p.allSatisfy { GoaliathDayRecommendationEngine.fits($0,day:date(0),now:date(19,day:3),occupied:occupied,drafts:p,calendar:calendar) })
    }
    @Test func lateDayAndEmptyCatalogUseFuturePlaceholders() {
        let p = GoaliathDayRecommendationEngine.suggest(day:date(0),now:date(16),style:.balanced,occupied:[],catalog:[:],calendar:calendar)
        #expect(!p.isEmpty)
        #expect(p.allSatisfy { $0.startsAt > date(16) && $0.sourceId == nil })
        #expect(!p.contains { $0.slot == "Breakfast" || $0.slot == "Lunch" })
        #expect(GoaliathDayRecommendationEngine.suggest(day:date(0),now:date(23,59),style:.balanced,occupied:[],catalog:[:],calendar:calendar).isEmpty)
    }
    @Test func savedRoutineRechecksTimeAndCatalog() {
        let routine = [GoaliathDayRoutineEntry(kind:.workout,title:"Old workout",details:"Old",slot:"Workout",minuteOfDay:1080,duration:45,sourceId:"unavailable")]
        let p = GoaliathDayRecommendationEngine.reuse(routine,day:date(0),now:date(19,day:3),occupied:[],catalog:[:],calendar:calendar)
        #expect(p.first?.sourceId == nil)
        #expect(p.first?.title == "Workout")
        #expect(p.first?.startsAt == date(18))
        #expect(GoaliathDayRecommendationEngine.reuse(routine,day:date(0),now:date(19),occupied:[],catalog:[:],calendar:calendar).isEmpty)
    }
    @Test func favoritesAndGoalsImproveRanking() {
        let choices = catalog["meal"]!
        #expect(GoaliathDayRecommendationEngine.ranked(choices,favorites:["dinner"],goals:[]).first?.id == "dinner")
        #expect(GoaliathDayRecommendationEngine.ranked(choices,favorites:[],goals:["Chicken bowl"]).first?.id == "lunch")
    }
    @Test func invalidEditAndDST() {
        let p = GoaliathDayProposal(kind:.task,title:"Task",slot:"Task",startsAt:date(23,45),endsAt:date(1,day:5))
        #expect(!GoaliathDayRecommendationEngine.fits(p,day:date(0),now:date(19,day:3),occupied:[],drafts:[],calendar:calendar))
        let spring = calendar.date(from:DateComponents(year:2026,month:3,day:8))!
        #expect(GoaliathDayRecommendationEngine.localTime(150,day:spring,calendar:calendar) == nil)
    }
    @Test func batchRoundTripKeepsStableIDs() throws {
        let p = GoaliathDayRecommendationEngine.suggest(day:date(0),now:date(19,day:3),style:.balanced,occupied:[],catalog:catalog,calendar:calendar)
        let batch = GoaliathDayPlanBatch(from:date(0),to:date(0,day:5),items:p)
        let decoded = try JSONDecoder().decode(GoaliathDayPlanBatch.self,from:JSONEncoder().encode(batch))
        #expect(decoded.items == p)
    }
}
