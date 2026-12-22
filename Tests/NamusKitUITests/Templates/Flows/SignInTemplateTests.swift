import NamusKitCore
import NamusKitTesting
import Observation
import SwiftUI
import Testing
@testable import NamusKitUI

/// The sign-in template: its two steps and Back, the consent it asks for before the app's submit runs, how a submit
/// ends and on which step it counts, what it writes, what its alternatives may do and say, its wiring through the bar's
/// proxy to the app's step, and its layout in both directions and at the largest text size.
///
/// Where VoiceOver moves can't be seen off screen: the move to the field is checked as the settlement that asks for
/// it, and the move itself is left to a device.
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

    /// A submit that awaits a URL session throws `URLError(.cancelled)` as the sign-in goes mid-submit: counted as a
    /// failure, it was written at error and marked the screen failed, with the warning haptic, on its way out.
    @Test("A submit cancelled with the screen's task, however the app reports it, ends cancelled and writes nothing")
    func cancelledByURLSession() async {
        let log = ComponentLog()
        let events = SignInTemplateEvents(log: log.log)
        let submit = Task { @MainActor in
            await SignInTemplateLook.run(.code, events: events) { _ in throw URLError(.cancelled) }
        }
        submit.cancel()
        #expect(await submit.value == .cancelled)
        #expect(log.written.isEmpty)
    }

    @Test("An ending counts only on the step it came from; a refusal or a failure there moves VoiceOver to the field")
    func settlements() {
        // But for a refused code: a code field says so itself, which a move would cut short.
        let wrongCode = SignInTemplateLook.Ending.rejected(.wrongCode)
        let invalid = SignInTemplateLook.Ending.rejected(.invalidIdentifier)
        #expect(SignInTemplateLook.settle(.accepted, of: .identifier, on: .identifier) == .moveOn(.code))
        #expect(SignInTemplateLook.settle(.accepted, of: .code, on: .code) == .nothing)
        #expect(SignInTemplateLook.settle(invalid, of: .identifier, on: .identifier) == .refuse(
            .invalidIdentifier,
            focusesField: true
        ))
        #expect(SignInTemplateLook.settle(wrongCode, of: .code, on: .code) == .refuse(.wrongCode, focusesField: false))
        #expect(SignInTemplateLook.settle(.failed, of: .code, on: .code) == .fail)
        #expect(SignInTemplateLook.settle(.cancelled, of: .code, on: .code) == .nothing)
        // People went back while the code was checked: what the app said of it isn't the identifier's.
        #expect(SignInTemplateLook.settle(wrongCode, of: .code, on: .identifier) == .nothing)
        #expect(SignInTemplateLook.settle(.failed, of: .code, on: .identifier) == .nothing)
        #expect(SignInTemplateLook.settle(.accepted, of: .code, on: .identifier) == .nothing)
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

/// The sign-in drawn as an app's screen holds it: its wiring through the bar's proxy to the app's step and the app's
/// submit, and what its alternatives tell VoiceOver.
@MainActor
extension SignInTemplateTests {
    @Test("Drawn, an identifier the app accepts moves the app's step on to the code")
    func drawnAcceptMovesOn() async throws {
        let box = StepBox(.identifier)
        let kept = KeptSignInProxy()
        func signIn() -> some View {
            SignInHost(step: box, kept: kept) { _ in }
        }
        let stage = Stage(signIn())
        try #require(kept.proxy).submit()
        stage.show(signIn())
        await settle()
        #expect(box.step == .code)
    }

    @Test("Drawn, a submit without the consent the app asks for says why under the checkbox, and never runs the app's")
    func drawnConsentRefusal() async throws {
        let box = StepBox(.identifier)
        let kept = KeptSignInProxy()
        let read = KeptAccessibility()
        let taps = ProxyTaps()
        func signIn() -> some View {
            SignInHost(step: box, kept: kept, consent: false) { _ in taps.submits += 1 }
                .overlayPreferenceValue(AppliedAccessibility.self) { applied in
                    read.keep(applied)
                }
        }
        let stage = Stage(signIn())
        #expect(!read.applied.contains(SignInTemplateLook.consentNeeded))
        try #require(kept.proxy).submit()
        stage.show(signIn())
        await settle()
        #expect(read.applied.contains(SignInTemplateLook.consentNeeded), "Agree to continue. shows under the checkbox")
        #expect(try #require(kept.proxy).rejection == .consentMissing)
        #expect(taps.submits == 0, "the app's submit never ran")
    }

    @Test("Drawn, the app's refusal of a code people went back from is written, but not handed to the identifier")
    func refusalAfterBack() async throws {
        let box = StepBox(.code)
        let kept = KeptSignInProxy()
        let gate = LoadGate()
        let log = ComponentLog()
        func signIn() -> some View {
            SignInHost(step: box, kept: kept) { _ in
                await gate.load()
                throw SignInRejection.wrongCode
            }
            .log(log.log)
        }
        let stage = Stage(signIn())
        try #require(kept.proxy).submit()
        stage.show(signIn())
        await settle()
        #expect(gate.started == 1, "the code is being checked")
        try #require(kept.proxy).back()
        stage.show(signIn())
        gate.open()
        await settle()
        stage.show(signIn())
        let proxy = try #require(kept.proxy)
        #expect(proxy.step == .identifier)
        #expect(proxy.rejection == nil)
        #expect(!proxy.isSubmitting)
        #expect(log.written.contains(LogCoverageTests.Written(.warning, "rejected step=code reason=wrongCode")))
    }

    @Test("While people haven't agreed, Apple's buttons, which take no taps, tell VoiceOver why: Agree to continue.")
    func alternativesSayWhy() {
        func hints(consent: Bool) -> [String] {
            AppliedAccessibilityReading.values(
                in: SignInTemplate(step: .constant(.identifier), consent: .constant(consent)) { _ in
                    Text(verbatim: "Phone number")
                } code: { _ in
                    EmptyView()
                } alternatives: {
                    Text(verbatim: "Sign in with Apple")
                } consentLabel: {
                    Text(verbatim: "I agree to the terms")
                } submit: { _ in }
                .frame(width: 390, height: 640)
            )
            .compactMap { AccessibilityWords($0).hint }
        }
        #expect(hints(consent: false).contains("Agree to continue."))
        #expect(!hints(consent: true).contains("Agree to continue."))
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

/// Where a test keeps the step an app would keep in its state, so the template moves it as it would the app's: and
/// observed, as an app's state is, so the template is drawn again as soon as the step changes, not only when something
/// else of its own changes later.
@MainActor
@Observable
private final class StepBox {
    var step: SignInStep

    init(_ step: SignInStep) {
        self.step = step
    }

    /// The step, as the binding the app hands the template.
    var binding: Binding<SignInStep> {
        Binding(get: { self.step }, set: { self.step = $0 })
    }
}

/// Where a test keeps the proxy the sign-in's bar was given, to submit and go back through it as the bar would.
@MainActor
private final class KeptSignInProxy {
    var proxy: SignInProxy?

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: SignInProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}

/// A sign-in as an app's screen holds one: its step kept in `step`, a field for each step, a consent checkbox where
/// `consent` is given, its bar's proxy kept in `kept`, and the app's `submit`.
private struct SignInHost: View {
    let step: StepBox
    let kept: KeptSignInProxy
    var consent: Bool?
    let submit: @MainActor (SignInStep) async throws -> Void

    init(
        step: StepBox,
        kept: KeptSignInProxy,
        consent: Bool? = nil,
        submit: @escaping @MainActor (SignInStep) async throws -> Void
    ) {
        self.step = step
        self.kept = kept
        self.consent = consent
        self.submit = submit
    }

    var body: some View {
        SignInTemplate(step: step.binding, consent: consent.map { Binding.constant($0) }) { _ in
            Text(verbatim: LogCoverageTests.appText)
        } code: { _ in
            Text(verbatim: LogCoverageTests.appText)
        } consentLabel: {
            Text(verbatim: LogCoverageTests.appText)
        } bar: { proxy in
            kept.keep(proxy)
        } submit: { submitted in
            try await submit(submitted)
        }
        .frame(width: 390, height: 640)
    }
}
