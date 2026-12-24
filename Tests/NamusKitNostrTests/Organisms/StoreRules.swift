import Foundation
@testable import NamusKitNostr
import NamusKitTesting

/// The relay vectors' `store-rules` area: what a relay keeps of the events it's sent, and how it answers each, as
/// NIP-01, NIP-09 and NIP-40 say. A case sends signed events to a relay, each on the relay's date, then reads what
/// the relay keeps at a later date.
///
/// `StoreRuleVectorTests` makes the area's file with ``InMemoryRelay``, and `InMemoryRelayTests` holds the relay to the
/// file as it's committed, as a relay's own tests hold that relay to it.
enum StoreRules {
    /// One event sent to the relay: the relay's date as it arrives, in whole seconds since 1970, and the event.
    struct Step: Codable, Sendable {
        let receivedAt: Int
        let event: Event
    }

    /// A case's input: the events sent, in order, and the date the relay is read at, no earlier than the last.
    struct Input: Codable, Sendable {
        let steps: [Step]
        let readAt: Int
    }

    /// The relay's answer to one event: whether it says OK, and its message.
    struct Answer: Codable, Sendable, Equatable {
        let accepted: Bool
        let message: String

        /// The answer `outcome` gives; a refusal without words for no answer, which a reachable relay never gives.
        init(_ outcome: PublishOutcome?) {
            switch outcome {
            case .accepted(let reason)?: self.init(accepted: true, message: reason.message)
            case .refused(let reason)?: self.init(accepted: false, message: reason.message)
            case .failed?, .timedOut?, nil: self.init(accepted: false, message: "")
            }
        }

        init(accepted: Bool, message: String) {
            self.accepted = accepted
            self.message = message
        }
    }

    /// What the relay makes of a case: its answer to each event, in order, and the IDs of the events it keeps at the
    /// date it's read, newest first and of one date the lower ID first, as a request with no filter gets them.
    struct Expect: Codable, Sendable, Equatable {
        let answers: [Answer]
        let stored: [String]
    }

    /// Sends a case's events to a new in-memory relay, each on its date, and reads the relay at the case's date.
    static func replay(_ input: Input) async -> Expect {
        let clock = ManualClock(startDate: Date(timeIntervalSince1970: 0))
        let relay = InMemoryRelay(url: relayURL, now: { clock.date })
        var answers: [Answer] = []
        for step in input.steps {
            clock.advance(to: TestInstant(offset: .seconds(step.receivedAt)))
            answers.append(Answer(await relay.publish(step.event, plan: PublishPlan()).outcomes[relayURL]))
        }
        clock.advance(to: TestInstant(offset: .seconds(input.readAt)))
        return Expect(answers: answers, stored: await relay.storedEvents.map { $0.id.hexEncodedString() })
    }
}
