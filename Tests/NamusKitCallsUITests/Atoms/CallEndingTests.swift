import Foundation
import NamusKitCalls
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitCallsUI

@Suite("Call ending")
struct CallEndingTests {
    // MARK: Duration

    @Test("A call's ending lasts from its connected date to its ended date")
    func durationFromDates() throws {
        let ending = try #require(CallEnding(makeCall(.ended(.hungUp), connectedAt: 10, endedAt: 282)))
        #expect(ending.duration == .seconds(272))
        #expect(ending.wasConnected)
        #expect(ending.reason == .hungUp)
        #expect(ending.direction == .outgoing)
    }

    @Test("A call that never connected has no duration; one without an ended date lasted no time")
    func missingDates() throws {
        let unanswered = try #require(CallEnding(makeCall(.ended(.unanswered), direction: .incoming, endedAt: 45)))
        #expect(unanswered.duration == nil)
        #expect(unanswered.wasConnected == false)
        let undated = try #require(CallEnding(makeCall(.ended(.remoteHungUp), connectedAt: 10)))
        #expect(undated.duration == .zero)
        #expect(undated.wasConnected)
    }

    @Test("Dates that run backwards, and negative durations, count as no time")
    func neverNegative() throws {
        let backwards = try #require(CallEnding(makeCall(.ended(.hungUp), connectedAt: 50, endedAt: 20)))
        #expect(backwards.duration == .zero)
        #expect(CallEnding(reason: .hungUp, direction: .outgoing, duration: .seconds(-5)).duration == .zero)
    }

    @Test("A live call has no ending", arguments: [
        CallState.idle, .outgoingRinging, .incomingRinging, .connecting, .connected, .reconnecting, .held
    ])
    func liveCallsHaveNone(state: CallState) {
        #expect(CallEnding(makeCall(state)) == nil)
    }

    // MARK: Words

    /// What the screen says for each reason, by direction, for a call that never connected.
    static let unconnectedWords: [ReasonRow<Text>] = [
        ReasonRow(.hungUp, Words.callEnded, Words.callEnded),
        ReasonRow(.declined, Words.callDeclined, Words.callDeclined),
        ReasonRow(.remoteHungUp, Words.missedCall, Words.noAnswer),
        ReasonRow(.remoteDeclined, Words.callDeclined, Words.callDeclined),
        ReasonRow(.remoteBusy, Words.onAnotherCall, Words.onAnotherCall),
        ReasonRow(.busy, Words.missedCall, Words.missedCall),
        ReasonRow(.unanswered, Words.missedCall, Words.noAnswer),
        ReasonRow(.silenced, Words.missedCall, Words.missedCall),
        ReasonRow(.couldNotConnect, Words.couldNotConnect, Words.couldNotConnect),
        ReasonRow(.connectionLost, Words.couldNotConnect, Words.couldNotConnect),
        ReasonRow(.failed, Words.callFailed, Words.callFailed),
        ReasonRow(.answeredElsewhere, Words.answeredElsewhere, Words.answeredElsewhere),
        ReasonRow(.declinedElsewhere, Words.declinedElsewhere, Words.declinedElsewhere)
    ]

    @Test("A call that never connected says why it ended, in words for its direction")
    func unconnectedText() {
        #expect(Set(Self.unconnectedWords.map(\.reason)) == Set(CallEndReason.allCases))
        for row in Self.unconnectedWords {
            #expect(CallEnding(reason: row.reason, direction: .incoming).text == row.incoming, "\(row.reason) incoming")
            #expect(CallEnding(reason: row.reason, direction: .outgoing).text == row.outgoing, "\(row.reason) outgoing")
        }
    }

    @Test(
        "A call that was through says it ended, with its length, or that it dropped",
        arguments: CallEndReason.allCases
    )
    func connectedText(reason: CallEndReason) {
        let ending = CallEnding(reason: reason, direction: .outgoing, duration: .seconds(272))
        switch reason {
        case .connectionLost, .failed, .couldNotConnect:
            #expect(ending.text == Words.callDropped)
        default:
            // SwiftUI's Text never equals another made with an interpolation, even of the same words, so the length's
            // words are checked as they're made (clockTime) and here only that no other ending's words show.
            #expect(ending.wasConnected)
            #expect(ending.text != Words.callDropped)
            #expect(ending.text != Words.callEnded)
            #expect(ending.text != Words.callDeclined)
            #expect(ending.text != Words.noAnswer)
        }
    }

    @Test("A call through for no time says only that it ended")
    func zeroLength() {
        #expect(CallEnding(reason: .hungUp, direction: .incoming, duration: .zero).text == Words.callEnded)
    }

    @Test("A length reads as a clock: minutes and seconds, then hours from an hour")
    func clockTime() {
        #expect(Words.clockTime(.seconds(272)) == "4:32")
        #expect(Words.clockTime(.seconds(5)) == "0:05")
        #expect(Words.clockTime(.seconds(3_660)) == "1:01:00")
        #expect(Words.clockTime(.seconds(-3)) == "0:00")
    }

    // MARK: Closing by itself

    @Test("A hang-up and a call here that didn't happen close by themselves; the person's own call that didn't stays")
    func closesByItself() {
        for reason in CallEndReason.allCases {
            let failed = reason == .couldNotConnect || reason == .failed
            #expect(CallEnding(reason: reason, direction: .incoming).closesByItself == !failed, "\(reason) incoming")
            #expect(
                CallEnding(reason: reason, direction: .outgoing).closesByItself == (reason == .hungUp),
                "\(reason) outgoing"
            )
            let connected = CallEnding(reason: reason, direction: .outgoing, duration: .seconds(9))
            #expect(connected.closesByItself == !(failed || reason == .connectionLost), "\(reason) connected")
        }
    }

    // MARK: Outcome

    @Test("An ending's outcome is the calls list's, for its reason, direction and whether it connected")
    func outcome() {
        for reason in CallEndReason.allCases {
            for direction in [Call.Direction.incoming, .outgoing] {
                for duration in [nil, Duration.seconds(3)] {
                    let ending = CallEnding(reason: reason, direction: direction, duration: duration)
                    #expect(ending.outcome == CallSummary.Outcome(
                        endReason: reason,
                        direction: direction,
                        wasConnected: duration != nil
                    ))
                }
            }
        }
    }
}
