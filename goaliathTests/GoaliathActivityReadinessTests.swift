import Foundation
import Testing
@testable import goaliath

struct GoaliathActivityReadinessTests {
    @Test func emptyEnvelopeDecodes() throws {
        let data = Data(#"{"card":null,"confirmedCount":2,"nextConfirmed":null,"refreshAfterSeconds":30}"#.utf8)
        let result = try GoaliathJSON.decoder.decode(GoaliathReadinessEnvelope.self, from: data)
        #expect(result.card == nil)
        #expect(result.confirmedCount == 2)
    }
    @Test func suppressionReasonDecodes() throws {
        let data = Data(#"{"card":null,"confirmedCount":2,"nextConfirmed":null,"refreshAfterSeconds":30,"reason":"buffer_full"}"#.utf8)
        let result = try GoaliathJSON.decoder.decode(GoaliathReadinessEnvelope.self, from: data)
        #expect(result.reason == "buffer_full")
    }
    @Test func prepareCardWithNoAvailableTimeDecodes() throws {
        let data = Data(#"{"card":{"id":"abc","key":"prep:1","mode":"prepare","heading":"Get ready","question":"Are you ready?","reason":"Preparation","parent":{"id":"1","title":"Workout","startsAt":"2026-12-04T12:00:00.000Z"},"activity":null,"actions":["ready","skip","snooze"]},"confirmedCount":1,"nextConfirmed":null,"refreshAfterSeconds":30}"#.utf8)
        let r = try GoaliathJSON.decoder.decode(GoaliathReadinessEnvelope.self, from:data)
        #expect(r.card?.activity == nil)
        #expect(r.card?.parent?.title == "Workout")
        #expect(r.card?.actions.contains("prepare") == false)
    }
    @Test func actionEncodingAndRetryID() throws {
        let request = GoaliathReadinessAction(promptId: "abc", action: "custom", title: "Lunch")
        let data = try GoaliathJSON.encoder.encode(request)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["requestId"] as? String == request.requestId)
        #expect(json["promptId"] as? String == "abc")
        #expect(json["title"] as? String == "Lunch")
        #expect(UUID(uuidString: request.requestId) != nil)
        #expect(GoaliathReadinessAction(promptId: "abc", action: "custom").requestId != request.requestId)
    }
}
