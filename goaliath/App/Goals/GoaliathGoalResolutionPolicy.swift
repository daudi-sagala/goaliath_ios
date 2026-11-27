import Foundation

/// Device-local cadence, isolated from SwiftUI for deterministic tests.
enum GoaliathGoalResolutionPolicy {
    static let interval: TimeInterval = 24 * 60 * 60
    static func key(for userID: String) -> String { "goaliath.goalResolution.next.\(userID)" }
    static func isDue(activeCount: Int, next: Date?, now: Date) -> Bool {
        activeCount < 3 && (next.map { $0 <= now } ?? true)
    }
}
