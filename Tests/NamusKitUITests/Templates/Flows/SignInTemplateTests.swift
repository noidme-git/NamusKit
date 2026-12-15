import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The sign-in template: its two steps and Back, the consent it asks for before the app's submit runs, how a submit
/// ends, what it writes, what its alternatives may do, and its layout in both directions and at the largest text size.
@MainActor
struct SignInTemplateTests {
    @Test("An accepted identifier moves on to the code; an accepted code leaves the next move to the app")
    func steps() {
        #expect(SignInTemplateLook.next(after: .identifier) == .code)
        #expect(SignInTemplateLook.next(after: .code) == nil)
    }

    @Test("Back shows on the code step only, in place of the navigation's own, which would leave the sign-in")
    func back() {
        #expect(SignInTemplateLook.showsBack(on: .code))
        #expect(!SignInTemplateLook.showsBack(on: .identifier))
    }

    @Test("Submitting without the consent the app asks for is refused before the app's submit, and written as such")
    func consentRefuses() {
        let log = ComponentLog()
        let start = SignInTemplateLook.start(
            .identifier,
            hasConsent: false,
            isSubmitting: false,
            events: SignInTemplateEvents(log: log.log)
        )
        #expect(start == .refused)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "submitted step=identifier"),
            LogCoverageTests.Written(.warning, "rejected step=identifier reason=consentMissing")
        ])
    }

    @Test(
        "A submit starts where consent was given or isn't asked for, and on the code step, which doesn't ask again",
        arguments: [(SignInStep.identifier, true as Bool?), (.identifier, nil), (.code, false), (.code, nil)]
    )
    func starts(step: SignInStep, hasConsent: Bool?) {
        let log = ComponentLog()
        let events = SignInTemplateEvents(log: log.log)
        let start = SignInTemplateLook.start(step, hasConsent: hasConsent, isSubmitting: false, events: events)
        #expect(start == .started)
        #expect(log.written == [LogCoverageTests.Written(.info, "submitted step=\(step)")])
    }

    @Test("A submit while one runs is ignored and written nowhere")
    func ignoredWhileSubmitting() {
        let log = ComponentLog()
        let events = SignInTemplateEvents(log: log.log)
        #expect(SignInTemplateLook.start(.code, hasConsent: nil, isSubmitting: true, events: events) == .ignored)
        #expect(log.written.isEmpty)
    }

    @Test("A submit ends accepted, rejected with the app's reason, failed, or cancelled, and writes the last three")
    func endings() async {
        let log = ComponentLog()
        let events = SignInTemplateEvents(log: log.log)
        let accepted = await SignInTemplateLook.run(.identifier, events: events) { _ in }
        let rejected = await SignInTemplateLook.run(.code, events: events) { _ in throw SignInRejection.wrongCode }
        let failed = await SignInTemplateLook.run(.code, events: events) { _ in throw SignInTestFailure.offline }
        let cancelled = await SignInTemplateLook.run(.code, events: events) { _ in throw CancellationError() }
        #expect(accepted == .accepted)
        #expect(rejected == .rejected(.wrongCode))
        #expect(failed == .failed)
        #expect(cancelled == .cancelled)
        #expect(log.written == [
            LogCoverageTests.Written(.warning, "rejected step=code reason=wrongCode"),
            LogCoverageTests.Written(.error, "failed step=code error=SignInTestFailure.offline")
        ])
    }

    @Test("The events write the step at notice, a submit at info, a refusal at warning and a failure at error")
    func entries() {
        let log = ComponentLog()
        let events = SignInTemplateEvents(log: log.log)
        events.step(.code)
        events.submitted(.code)
        events.rejected(.code, reason: .expiredCode)
        events.failed(.identifier, SignInTestFailure.offline)
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "step step=code"),
            LogCoverageTests.Written(.info, "submitted step=code"),
            LogCoverageTests.Written(.warning, "rejected step=code reason=expiredCode"),
            LogCoverageTests.Written(.error, "failed step=identifier error=SignInTestFailure.offline")
        ])
        #expect(log.sink.entries.map(\.category) == Array(repeating: SignInTemplateEvents.category, count: 4))
    }

    @Test("Drawn under a log, it writes each step it shows, never the app's words")
    func drawnSteps() {
        let log = ComponentLog()
        func signIn(_ step: SignInStep) -> some View {
            SignInTemplate(step: .constant(step)) { _ in
                Text(verbatim: LogCoverageTests.appText)
            } code: { _ in
                Text(verbatim: LogCoverageTests.appText)
            } submit: { _ in }
            .frame(width: 390, height: 640)
            .log(log.log)
        }
        let stage = Stage(signIn(.identifier))
        stage.show(signIn(.code))
        let written = log.sink.entries.filter { $0.category == SignInTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "step step=identifier"),
            LogCoverageTests.Written(.notice, "step step=code")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Its one word of its own says why it refused a submit for want of consent, keyed to the template")
    func words() {
        #expect(SignInTemplateLook.consentNeededWords.key == "sign-in-template.consent-needed")
    }

    @Test("Apple's sign-in and passkey buttons take taps only once people have agreed, where the app asks them to")
    func alternatives() {
        #expect(SignInTemplateLook.alternativesEnabled(hasConsent: nil))
        #expect(SignInTemplateLook.alternativesEnabled(hasConsent: true))
        #expect(!SignInTemplateLook.alternativesEnabled(hasConsent: false))
    }

    @Test("The proxy carries the step, the app's reason for a refusal and a failure, and submits and goes back")
    func proxy() {
        let taps = ProxyTaps()
        let proxy = SignInProxy(
            step: .code,
            isSubmitting: false,
            rejection: .wrongCode,
            hasFailed: false,
            submit: { taps.submits += 1 },
            back: { taps.backs += 1 }
        )
        proxy.submit()
        proxy.back()
        proxy.submit()
        #expect(proxy.step == .code)
        #expect(proxy.rejection == .wrongCode)
        #expect(!proxy.hasFailed)
        #expect(taps.submits == 2)
        #expect(taps.backs == 1)
    }

    @Test(
        "A step's content leads: its first part is on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func stepLeads(direction: LayoutDirection) throws {
        let signIn = SignInTemplate(step: .constant(.identifier)) { _ in
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        } code: { _ in
            EmptyView()
        } submit: { _ in }
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: signIn,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size its brand, field, consent and footnote scroll inside the screen")
    func largestText() throws {
        let signIn = SignInTemplate(step: .constant(.identifier), consent: .constant(false)) { _ in
            Text(verbatim: "Your phone number, with its country code")
        } code: { _ in
            EmptyView()
        } brand: {
            Text(verbatim: "Welcome back to the shop")
        } consentLabel: {
            Text(verbatim: "I agree to the terms of service and the privacy policy")
        } footnote: {
            Text(verbatim: "We'll text you a code to check it's you. Messaging rates may apply.")
        } submit: { _ in }
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(signIn, width: 390, height: 640, family: .solid, direction: .leftToRight)
    }
}

/// A failure a test's submit throws, as an app's network would.
enum SignInTestFailure: Error {
    case offline
}

/// How many times a test's proxy submitted and went back.
@MainActor
private final class ProxyTaps {
    var submits = 0
    var backs = 0
}
