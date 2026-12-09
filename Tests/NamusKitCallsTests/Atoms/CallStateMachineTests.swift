import Testing
@testable import NamusKitCalls

/// A state a machine reaches by a path of events, and where each event allowed there takes it.
struct TransitionCase: Sendable, CustomTestStringConvertible {
    let name: String
    let path: [CallEvent]
    let allowed: [CallEvent: CallState]

    var testDescription: String { name }
}

private let every: [CallEvent] = [
    .dialed, .received, .answered, .remoteAnswered, .connected, .connectionLost, .held, .resumed, .ended(.hungUp)
]

private let toEnded: [CallEvent: CallState] = [.ended(.hungUp): .ended(.hungUp)]

private let cases: [TransitionCase] = [
    TransitionCase(name: "idle", path: [], allowed: [.dialed: .outgoingRinging, .received: .incomingRinging]),
    TransitionCase(
        name: "outgoingRinging",
        path: [.dialed],
        allowed: toEnded.merging([.remoteAnswered: .connecting, .connected: .outgoingRinging]) { $1 }
    ),
    TransitionCase(
        name: "incomingRinging",
        path: [.received],
        allowed: toEnded.merging([.answered: .connecting, .connected: .incomingRinging]) { $1 }
    ),
    TransitionCase(
        name: "outgoingRinging, media through",
        path: [.dialed, .connected],
        allowed: toEnded.merging([
            .remoteAnswered: .connected, .connected: .outgoingRinging, .connectionLost: .outgoingRinging
        ]) { $1 }
    ),
    TransitionCase(
        name: "incomingRinging, media through",
        path: [.received, .connected],
        allowed: toEnded.merging([
            .answered: .connected, .connected: .incomingRinging, .connectionLost: .incomingRinging
        ]) { $1 }
    ),
    TransitionCase(
        name: "connecting",
        path: [.received, .answered],
        allowed: toEnded.merging([.connected: .connected, .held: .held]) { $1 }
    ),
    TransitionCase(
        name: "connected",
        path: [.received, .answered, .connected],
        allowed: toEnded.merging([.connectionLost: .reconnecting, .held: .held]) { $1 }
    ),
    TransitionCase(
        name: "reconnecting",
        path: [.dialed, .remoteAnswered, .connected, .connectionLost],
        allowed: toEnded.merging([.connected: .connected, .held: .held]) { $1 }
    ),
    TransitionCase(
        name: "held while connecting",
        path: [.received, .answered, .held],
        allowed: toEnded.merging([.connected: .held, .resumed: .connecting]) { $1 }
    ),
    TransitionCase(
        name: "held while connected",
        path: [.received, .answered, .connected, .held],
        allowed: toEnded.merging([.connected: .held, .connectionLost: .held, .resumed: .connected]) { $1 }
    ),
    TransitionCase(
        name: "held while reconnecting",
        path: [.received, .answered, .connected, .connectionLost, .held],
        allowed: toEnded.merging([.connected: .held, .connectionLost: .held, .resumed: .reconnecting]) { $1 }
    ),
    TransitionCase(name: "ended", path: [.received, .ended(.declined)], allowed: [:])
]

@Suite("Call state machine")
struct CallStateMachineTests {
    @Test("A new machine is idle")
    func startsIdle() {
        #expect(CallStateMachine().state == .idle)
    }

    @Test("Each state takes exactly the events its rules allow", arguments: cases)
    func everyTransition(_ testCase: TransitionCase) throws {
        for event in every {
            var machine = CallStateMachine()
            for step in testCase.path {
                try machine.apply(step)
            }
            let before = machine.state
            if let expected = testCase.allowed[event] {
                #expect(machine.canApply(event), "\(testCase.name) should take \(event)")
                try machine.apply(event)
                #expect(machine.state == expected, "\(testCase.name) + \(event)")
            } else {
                #expect(!machine.canApply(event), "\(testCase.name) shouldn't take \(event)")
                #expect(throws: CallError.invalidTransition(from: before, event: event)) {
                    try machine.apply(event)
                }
                #expect(machine.state == before, "a refused event changes nothing")
            }
        }
    }

    @Test(
        "Every live state can end, for any reason, and an ended call stays ended",
        arguments: CallEndReason.allCases
    )
    func endsForAnyReason(_ reason: CallEndReason) throws {
        for testCase in cases where testCase.name != "idle" && testCase.name != "ended" {
            var machine = CallStateMachine()
            for step in testCase.path {
                try machine.apply(step)
            }
            try machine.apply(.ended(reason))
            #expect(machine.state == .ended(reason))
            #expect(throws: CallError.self) { try machine.apply(.ended(.hungUp)) }
        }
    }

    @Test("A call whose media came through while it rang is connected as it's answered, either way")
    func connectedWhileRinging() throws {
        var incoming = CallStateMachine()
        for event: CallEvent in [.received, .connected, .connected, .answered] {
            try incoming.apply(event)
        }
        #expect(incoming.state == .connected)

        var outgoing = CallStateMachine()
        for event: CallEvent in [.dialed, .connected, .remoteAnswered] {
            try outgoing.apply(event)
        }
        #expect(outgoing.state == .connected)
    }

    @Test("Media that came through while the call rang, then dropped, leaves the answer to connect as usual")
    func lostWhileRinging() throws {
        var machine = CallStateMachine()
        for event: CallEvent in [.received, .connected, .connectionLost, .answered] {
            try machine.apply(event)
        }
        #expect(machine.state == .connecting)
    }

    @Test("A call held while connecting comes back connected when its media came through meanwhile")
    func heldWhileConnectingThenConnected() throws {
        var machine = CallStateMachine()
        for event: CallEvent in [.received, .answered, .held, .connected] {
            try machine.apply(event)
        }
        #expect(machine.state == .held)
        try machine.apply(.resumed)
        #expect(machine.state == .connected)
    }

    @Test("A held call follows the media up and down, and resumes where it last was")
    func heldFollowsMedia() throws {
        var machine = CallStateMachine()
        let events: [CallEvent] = [
            .dialed, .remoteAnswered, .connected, .held, .connectionLost, .connected, .connectionLost
        ]
        for event in events {
            try machine.apply(event)
        }
        #expect(machine.state == .held)
        try machine.apply(.resumed)
        #expect(machine.state == .reconnecting)
    }

    @Test("A call that was held and resumed can be held again")
    func holdsAgain() throws {
        var machine = CallStateMachine()
        for event: CallEvent in [.received, .answered, .connected, .held, .resumed, .held, .resumed] {
            try machine.apply(event)
        }
        #expect(machine.state == .connected)
    }

    @Test("The state's helpers say whether it's live and ringing")
    func stateHelpers() {
        #expect(!CallState.idle.isLive)
        #expect(!CallState.ended(.failed).isLive)
        for state: CallState in [.outgoingRinging, .incomingRinging, .connecting, .connected, .reconnecting, .held] {
            #expect(state.isLive)
        }
        #expect(CallState.outgoingRinging.isRinging)
        #expect(CallState.incomingRinging.isRinging)
        #expect(!CallState.connecting.isRinging)
    }
}
