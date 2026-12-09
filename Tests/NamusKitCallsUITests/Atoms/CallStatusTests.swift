import Foundation
import NamusKitCalls
import SwiftUI
import Testing
@testable import NamusKitCallsUI

@Suite("Call status")
struct CallStatusTests {
    @Test("Each state of a call has the status its screen shows")
    func statesMapToStatuses() {
        let now = at(500)
        func status(_ call: Call, ringing: Bool = false, still: Bool = false) -> CallStatus {
            CallStatus(call, isRingingRemotely: ringing, isStillConnecting: still, now: now)
        }
        #expect(status(makeCall(.idle)) == .calling)
        #expect(status(makeCall(.outgoingRinging)) == .calling)
        #expect(status(makeCall(.outgoingRinging), ringing: true) == .ringing)
        #expect(status(makeCall(.incomingRinging, direction: .incoming)) == .incoming(hasVideo: false))
        #expect(status(makeCall(.incomingRinging, direction: .incoming, hasVideo: true)) == .incoming(hasVideo: true))
        #expect(status(makeCall(.connecting)) == .connecting)
        #expect(status(makeCall(.connecting), still: true) == .stillConnecting)
        #expect(status(makeCall(.connected, connectedAt: 10)) == .connected(since: at(10)))
        #expect(status(makeCall(.reconnecting, connectedAt: 10)) == .reconnecting)
        #expect(status(makeCall(.held, connectedAt: 10)) == .onHold)
    }

    @Test("A connected call without a connected date counts from now")
    func connectedWithoutDate() {
        let status = CallStatus(makeCall(.connected), isRingingRemotely: false, isStillConnecting: false, now: at(42))
        #expect(status == .connected(since: at(42)))
        #expect(status.connectedDate == at(42))
    }

    @Test("A call's ringing elsewhere and still connecting matter only in their own states")
    func flagsOnlyInTheirStates() {
        let connected = makeCall(.connected, connectedAt: 1)
        let status = CallStatus(connected, isRingingRemotely: true, isStillConnecting: true, now: at(2))
        #expect(status == .connected(since: at(1)))
        let ringingHere = makeCall(.incomingRinging, direction: .incoming)
        #expect(CallStatus(ringingHere, isRingingRemotely: true, isStillConnecting: true, now: at(2))
            == .incoming(hasVideo: false))
    }

    @Test("An ended call's status carries its ending, with how long it was through")
    func endedCarriesEnding() {
        let call = makeCall(.ended(.remoteHungUp), connectedAt: 10, endedAt: 70)
        let status = CallStatus(call, isRingingRemotely: false, isStillConnecting: false, now: at(100))
        #expect(status == .ended(CallEnding(reason: .remoteHungUp, direction: .outgoing, duration: .seconds(60))))
    }

    @Test("Every status but a connected one has words; only a connected one has a date")
    func wordsAndDates() {
        let statuses: [CallStatus] = [
            .calling, .ringing, .incoming(hasVideo: false), .incoming(hasVideo: true), .connecting, .stillConnecting,
            .reconnecting, .onHold, .ended(CallEnding(reason: .hungUp, direction: .outgoing))
        ]
        for status in statuses {
            #expect(status.text != nil, "\(status)")
            #expect(status.connectedDate == nil, "\(status)")
        }
        let connected = CallStatus.connected(since: at(3))
        #expect(connected.text == nil)
        #expect(connected.connectedDate == at(3))
    }

    @Test("The status's words are the kit's own")
    func words() {
        #expect(CallStatus.calling.text == Words.calling)
        #expect(CallStatus.ringing.text == Words.ringing)
        #expect(CallStatus.incoming(hasVideo: false).text == Words.incomingVoiceCall)
        #expect(CallStatus.incoming(hasVideo: true).text == Words.incomingVideoCall)
        #expect(CallStatus.connecting.text == Words.connecting)
        #expect(CallStatus.stillConnecting.text == Words.stillConnecting)
        #expect(CallStatus.reconnecting.text == Words.reconnecting)
        #expect(CallStatus.onHold.text == Words.onHold)
        let ending = CallEnding(reason: .remoteDeclined, direction: .outgoing)
        #expect(CallStatus.ended(ending).text == ending.text)
    }

    @Test("A status's name for logs never holds a date")
    func logNames() {
        #expect(CallStatus.connected(since: at(3)).logName == "connected")
        #expect(CallStatus.incoming(hasVideo: true).logName == "incoming video")
        #expect(CallStatus.ended(CallEnding(reason: .unanswered, direction: .incoming)).logName == "ended (unanswered)")
    }
}
