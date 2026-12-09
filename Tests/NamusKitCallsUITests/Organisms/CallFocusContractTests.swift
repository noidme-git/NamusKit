import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsUI

/// The call screen picks its call over the calls as its stream of updates has them, with the same rule as
/// NamusKitCalls' `CallCenter.activeCall`: these tests hold the two to one answer in every arrangement of calls the
/// center makes, so a change to what the center calls active shows here.
@MainActor
@Suite("The screen's call is the center's active call", .timeLimit(.minutes(1)))
struct CallFocusContractTests {
    /// Expects the screen's choice over the center's calls to agree with the center.
    func expectAgreement(_ center: CallCenter, sourceLocation: SourceLocation = #_sourceLocation) {
        let shown = CallPresentationPolicy.focus(center.calls).shown
        if let active = center.activeCall {
            #expect(shown?.id == active.id, sourceLocation: sourceLocation)
        } else if let shown {
            #expect([CallState.incomingRinging, .held].contains(shown.state), sourceLocation: sourceLocation)
        }
    }

    @Test("Through every state of one call, and two with call waiting")
    func agreement() async throws {
        let app = await Harness(callWaiting: .holdActiveCall, startsModel: false)
        let center = app.center
        expectAgreement(center)
        let first = try await app.dial()
        expectAgreement(center)
        center.reportAnswered(first.id)
        expectAgreement(center)
        center.reportConnected(first.id)
        expectAgreement(center)
        center.reportConnectionLost(first.id)
        expectAgreement(center)
        center.reportConnected(first.id)
        let second = try await app.ring()
        expectAgreement(center)
        try center.answer(second.id)
        expectAgreement(center)
        center.reportConnected(second.id)
        expectAgreement(center)
        try center.end(second.id)
        expectAgreement(center)
        let third = try await app.ring(lee)
        expectAgreement(center)
        try center.end(first.id)
        expectAgreement(center)
        try center.end(third.id)
        expectAgreement(center)
    }
}
