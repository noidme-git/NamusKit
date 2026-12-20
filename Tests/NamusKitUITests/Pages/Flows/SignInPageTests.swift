import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Signing in with a mobile number and the code sent to it: the number each calling code takes, a number or code the
/// sample refuses and why, the wait before a new code, the consent that starts off, going back to change the number,
/// what each state writes (never the number or a code), and its drawing in both directions and at the largest text
/// size.
@MainActor
struct SignInPageTests {
    private static let now = SampleChats.moment

    /// What a log must never hold: the numbers typed and the codes, typed and sent.
    private static let typed = ["9000000100", "98765", "135791", SignInDraft.sentCode, "+91"]

    @Test("Each state opens on its step, with the refusal it shows")
    func states() {
        let steps = SignInState.allCases.map { SignInDraft($0, now: Self.now).step }
        #expect(steps == [.identifier, .identifier, .code, .code, .code])
        let refusals = SignInState.allCases.map { SignInDraft($0, now: Self.now).refusal }
        #expect(refusals == [nil, .invalidIdentifier, nil, .wrongCode, nil])
    }

    @Test("The consent starts off: no one agrees to the terms before they tick them")
    func consent() {
        #expect(!SignInDraft(.phone, now: Self.now).agrees)
    }

    @Test("A number its code doesn't take is refused and said why; a good one sends a code, and another waits")
    func number() throws {
        var draft = SignInDraft(.phone, now: Self.now)
        draft.number = "98765"
        #expect(throws: SignInRejection.invalidIdentifier) {
            try draft.submit(.identifier, at: Self.now)
        }
        #expect(draft.refusal == .invalidIdentifier)
        draft.number = "9000000100"
        try draft.submit(.identifier, at: Self.now)
        #expect(draft.refusal == nil)
        #expect(draft.resendAvailableAt == Self.now.addingTimeInterval(SignInDraft.resendWait))
        #expect(SignInDraft.resendWait == 30)
    }

    @Test("Each calling code takes its own count of digits, starting with its own, and only digits", arguments: [
        (91, "9000000100", true),
        (91, "900000010", false),
        (971, "501234567", true),
        (971, "601234567", false),
        (65, "81234567", true),
        (65, "61234567", false),
        (65, "9000000100", false),
        (91, "90000a0100", false)
    ])
    func numberLengths(code: Int, number: String, isValid: Bool) throws {
        var draft = SignInDraft(.phone, now: Self.now)
        draft.callingCode = try #require(SampleCallingCodes.all.first { $0.number == code })
        draft.number = number
        #expect(draft.isNumberValid == isValid)
    }

    @Test("A wrong code is refused and said why; the code sent signs the person in")
    func code() throws {
        var draft = SignInDraft(.code, now: Self.now)
        draft.code = "111111"
        #expect(throws: SignInRejection.wrongCode) {
            try draft.submit(.code, at: Self.now)
        }
        #expect(draft.refusal == .wrongCode)
        #expect(!draft.isSignedIn)
        draft.code = SignInDraft.sentCode
        try draft.submit(.code, at: Self.now)
        #expect(draft.refusal == nil)
        #expect(draft.isSignedIn)
    }

    @Test("A new code waits its turn; sending one clears the code typed and the refusal, and starts the wait again")
    func resend() {
        #expect(SignInDraft(.code, now: Self.now).resendAvailableAt > Self.now)
        #expect(SignInDraft(.resendReady, now: Self.now).resendAvailableAt <= Self.now)
        var draft = SignInDraft(.wrongCode, now: Self.now)
        let later = Self.now.addingTimeInterval(45)
        draft.resend(at: later)
        #expect(draft.code.isEmpty)
        #expect(draft.refusal == nil)
        #expect(draft.resendAvailableAt == later.addingTimeInterval(SignInDraft.resendWait))
    }

    @Test("Going back to change the number takes the code's refusal away")
    func back() {
        var draft = SignInDraft(.wrongCode, now: Self.now)
        draft.step = .identifier
        #expect(draft.refusal == nil)
    }

    @Test("Each state is drawn on its step, and nothing written carries the number or a code", arguments: [
        (SignInState.phone, "identifier"),
        (.invalidNumber, "identifier"),
        (.code, "code"),
        (.wrongCode, "code"),
        (.resendReady, "code")
    ])
    func written(state: SignInState, step: String) {
        let entries = PageChecks.entries(of: NavigationStack { SignInPage(state: state, now: Self.now) })
        let written = PageChecks.written(entries, in: SignInTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        #expect(written.contains(LogCoverageTests.Written(.notice, "step step=\(step)")))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.typed)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: SignInState.allCases)
    func draws(state: SignInState) throws {
        try PageChecks.expectDraws(SignInPage(state: state, now: Self.now))
    }

    @Test("At the largest text size both steps still draw inside a phone's screen, in both directions",
          arguments: [SignInState.invalidNumber, .wrongCode])
    func largestText(state: SignInState) throws {
        try PageChecks.expectDraws(
            SignInPage(state: state, now: Self.now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: SignInPage(state: .phone, now: Self.now).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
