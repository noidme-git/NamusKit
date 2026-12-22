import Foundation
@testable import NamusKitMesh
import Testing

/// How a radio's connection attempts as a central share its connections, and give way once their time runs out.
@Suite struct ConnectionAttemptsTests {
    /// Attempts by device number, each with a name standing for the radio's handle on the device.
    func attempts(limit: Int = 2) -> ConnectionAttempts<Int, String> {
        ConnectionAttempts(limit: limit, timeout: .seconds(10))
    }

    @Test func attemptsShareTheRoomWithTheLinksOpen() {
        var attempts = attempts(limit: 3)
        let first = attempts.begin(1, target: "one", linked: 1, at: .zero)
        let second = attempts.begin(2, target: "two", linked: 1, at: .zero)
        let third = attempts.begin(3, target: "three", linked: 1, at: .zero)
        #expect(first && second)
        #expect(!third, "two attempts and a link fill three")
        #expect(attempts.count == 2)
    }

    @Test func anAttemptThatRunsOutOfTimeFreesItsRoom() {
        var attempts = attempts()
        _ = attempts.begin(1, target: "one", linked: 0, at: .zero)
        _ = attempts.begin(2, target: "two", linked: 0, at: .seconds(4))
        #expect(attempts.nextDeadline == .seconds(10))

        let early = attempts.removeExpired(at: .seconds(9))
        #expect(early.isEmpty)
        let due = attempts.removeExpired(at: .seconds(10))
        #expect(due == ["one"])
        #expect(!attempts.contains(1))
        #expect(attempts.nextDeadline == .seconds(14))
        let next = attempts.begin(3, target: "three", linked: 0, at: .seconds(10))
        #expect(next, "the room is free again")
    }

    @Test func anAttemptThatEndsFreesItsRoomAndHandsBackItsTarget() {
        var attempts = attempts(limit: 1)
        _ = attempts.begin(1, target: "one", linked: 0, at: .zero)
        let ended = attempts.end(1)
        let endedAgain = attempts.end(1)
        #expect(ended == "one")
        #expect(endedAgain == nil, "it ended already")
        #expect(attempts.nextDeadline == nil)
        let next = attempts.begin(2, target: "two", linked: 0, at: .zero)
        #expect(next)
    }

    @Test func anAttemptUnderWayIsntBegunAgain() {
        var attempts = attempts(limit: 1)
        _ = attempts.begin(1, target: "one", linked: 0, at: .zero)
        let again = attempts.begin(1, target: "one again", linked: 0, at: .seconds(5))
        #expect(again)
        #expect(attempts.nextDeadline == .seconds(10), "it keeps its own time")
        #expect(attempts.count == 1)
    }

    @Test func stoppingEndsEveryAttempt() {
        var attempts = attempts()
        _ = attempts.begin(1, target: "one", linked: 0, at: .zero)
        _ = attempts.begin(2, target: "two", linked: 0, at: .zero)
        let stopped = attempts.removeAll()
        #expect(stopped.sorted() == ["one", "two"])
        #expect(attempts.count == 0)
        #expect(attempts.nextDeadline == nil)
    }
}
