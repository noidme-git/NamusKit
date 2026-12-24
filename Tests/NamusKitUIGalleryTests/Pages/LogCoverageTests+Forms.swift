import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    // MARK: - Driving the form and common components, as ``drive(_:into:)`` asks

    /// Draws a ``PhoneField`` the app's check turns invalid and valid again, then taps its code through the seam its
    /// button calls, and returns what it writes.
    static func drivePhoneField(_ log: Log) -> [Written] {
        func field(isValid: Bool) -> some View {
            PhoneField(
                code: CallingCode(region: Locale.Region("IN"), number: 91),
                number: .constant(appText),
                isValid: isValid
            ) {}
            .log(log)
        }
        let stage = Stage(field(isValid: false))
        stage.show(field(isValid: true))
        PhoneFieldLook.chooseCode({}, events: PhoneFieldEvents(log: log))
        return [
            Written(.warning, "invalid"),
            Written(.debug, "valid"),
            Written(.info, "codeTapped")
        ]
    }

    /// Draws a ``CheckedField`` labelled with the app's text and holding it, then submits a value its rule refuses and
    /// one it checks through the seam its button calls, then writes a check's three endings through its events, as its
    /// task does, and returns what it writes.
    static func driveCheckedField(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        _ = Stage(
            CheckedField(words, text: .constant(appText), actionTitle: words) { _ in .accepted(words) }
                .frame(width: 360)
                .log(log)
        )
        let events = CheckedFieldEvents(log: log)
        let quiet = Announcer { _ in }
        let english = Locale(identifier: "en")
        let rules: [(String) -> ValidationMessage?] = [{ ValidationMessage($0, reason: .tooShort) }, { _ in nil }]
        for validate in rules {
            _ = CheckedFieldLook.submit(
                appText,
                validate: validate,
                events: events,
                locale: english,
                announcer: quiet
            )
        }
        events.accepted()
        events.rejected(.unavailable, by: .check)
        events.failed(CheckedFieldFailure.offline)
        return [
            Written(.info, "submitted"),
            Written(.warning, "rejected reason=tooShort by=rule"),
            Written(.info, "submitted"),
            Written(.info, "accepted"),
            Written(.warning, "rejected reason=unavailable by=check"),
            Written(.error, "failed error=CheckedFieldFailure.offline")
        ]
    }

    /// Why a checked field's check failed.
    private enum CheckedFieldFailure: Error {
        /// As a network would.
        case offline
    }

    /// Draws a ``FormField`` the app gives errors, then takes off, and whose words go over its limit and back, then
    /// shows and hides a secure one through the seam its button calls, then draws one that shows up over its limit,
    /// then chooses an option through the seam a menu field's picker calls, then types the app's text and digits into a
    /// value field through the seam its input calls, which drops the text, and returns what it writes.
    static func driveFormField(_ log: Log) -> [Written] {
        func field(error: ValidationMessage?, text: String) -> some View {
            FormField(
                Text(verbatim: appText),
                text: .constant(text),
                prompt: Text(verbatim: appText),
                help: Text(verbatim: appText),
                error: error,
                limit: appText.count,
                isRequired: true,
                isSecure: true
            )
            .log(log)
        }
        let stage = Stage(field(error: nil, text: appText))
        stage.show(field(error: ValidationMessage(appText, reason: .format), text: appText))
        stage.show(field(error: ValidationMessage(Text(verbatim: appText), reason: .missing), text: appText))
        stage.show(field(error: nil, text: appText))
        stage.show(field(error: nil, text: appText + appText))
        stage.show(field(error: nil, text: appText))
        let isRevealed = HeldValue(false)
        FormFieldLook.toggleReveal(isRevealed.binding, events: FormFieldEvents(log: log))
        FormFieldLook.toggleReveal(isRevealed.binding, events: FormFieldEvents(log: log))
        _ = Stage(field(error: nil, text: appText + appText))
        FormFieldLook.choose(
            appText,
            selection: HeldValue<String?>(nil).binding,
            options: [FilterFacet.Option(id: appText, title: Text(verbatim: appText))],
            events: FormFieldEvents(log: log)
        )
        _ = FormFieldLook.typed(
            appText + "12",
            entry: NumberEntry(format: .number, fractionDigits: nil),
            locale: Locale(identifier: "en_US"),
            events: FormFieldEvents(log: log)
        )
        return [
            Written(.warning, "invalid reason=format"),
            Written(.warning, "invalid reason=missing"),
            Written(.debug, "valid"),
            Written(.warning, "overLimit"),
            Written(.debug, "withinLimit"),
            Written(.info, "revealToggled isOn=true"),
            Written(.info, "revealToggled isOn=false"),
            Written(.warning, "overLimit"),
            Written(.info, "chosen index=0"),
            Written(.debug, "trimmed")
        ]
    }

    /// Draws a ``CooldownButton`` cooling down, then ready, then taps it through the seam its button calls, and
    /// returns what it writes.
    static func driveCooldownButton(_ log: Log) -> [Written] {
        func button(availableAt: Date) -> some View {
            CooldownButton(appText, availableAt: availableAt) {}.log(log)
        }
        let stage = Stage(button(availableAt: .distantFuture))
        stage.show(button(availableAt: .distantPast))
        _ = CooldownButtonLook.tap(isWorking: false, events: CooldownButtonEvents(log: log))
        return [
            Written(.debug, "phaseChanged phase=cooling"),
            Written(.debug, "phaseChanged phase=ready"),
            Written(.info, "tapped")
        ]
    }

    /// Taps a ``Footnote``'s "Learn More" through the seam its button calls, then shows its sheet and dismisses it,
    /// and returns what it writes.
    static func driveFootnote(_ log: Log) -> [Written] {
        let isShowingMore = HeldValue(false)
        func sheet(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                FootnoteSheet(explanation: Text(verbatim: appText))
            }
            .log(log)
        }
        // Drawing the footnote writes nothing.
        _ = Stage(Footnote(Text(verbatim: appText), learnMore: Text(verbatim: appText)).log(log))
        FootnoteLook.learnMore(isShowingMore.binding, events: FootnoteEvents(log: log))
        let stage = Stage(sheet(isShown: true))
        stage.show(sheet(isShown: false))
        return [
            Written(.info, "learnMoreTapped"),
            Written(.notice, "sheetShown"),
            Written(.notice, "sheetDismissed")
        ]
    }

    /// Draws ``GatedContent`` locked, then requested, then unlocked and gone, with its action tapped through the seam
    /// its button calls, and returns what it writes.
    static func driveGatedContent(_ log: Log) -> [Written] {
        func gated(_ state: GateState, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                GatedContent(
                    state: state,
                    reason: .acceptance,
                    message: Text(verbatim: appText),
                    actionTitle: Text(verbatim: appText),
                    action: {},
                    content: { Text(verbatim: appText) }
                )
            }
            .log(log)
        }
        let stage = Stage(gated(.locked))
        GatedContentLook.tap({}, reason: .acceptance, events: GatedContentEvents(log: log))
        stage.show(gated(.requested))
        stage.show(gated(.unlocked))
        stage.show(gated(.unlocked, isShown: false))
        return [
            Written(.notice, "appeared state=locked reason=acceptance"),
            Written(.info, "actionTapped reason=acceptance"),
            Written(.notice, "changed state=requested reason=acceptance"),
            Written(.notice, "changed state=unlocked reason=acceptance"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``SponsoredMark``, then taps its information button through the seam the button calls, and returns
    /// what it writes.
    static func driveSponsoredMark(_ log: Log) -> [Written] {
        // Drawing it writes nothing.
        _ = Stage(SponsoredMark {}.log(log))
        SponsoredMarkLook.explain({}, events: SponsoredMarkEvents(log: log))
        return [Written(.info, "explainTapped")]
    }

    /// Taps links in words that confirm them, through the seam their `openURL` action calls: one that asks, one in
    /// another alphabet, one that opens at once, one that isn't a web link, then opens one and cancels one as the
    /// question's buttons do, and returns what it writes.
    static func driveLinkConfirmation(_ log: Log) -> [Written] {
        // Drawing it writes nothing.
        _ = Stage(Text(verbatim: appText).confirmsOpeningLinks().log(log))
        let events = LinkConfirmationEvents(log: log)
        var asked: [AskedLink] = []
        func tap(_ address: String, _ confirmation: LinkConfirmation) {
            guard let url = URL(string: address) else { return }
            let question = LinkQuestion()
            _ = LinkConfirmationLook.handle(
                url,
                confirmation: confirmation,
                question: question,
                opening: OpenURLAction { _ in .handled },
                events: events
            )
            asked += [question.asking].compactMap(\.self)
        }
        tap("https://example.com/guide", .always)
        tap("https://xn--bnk-6cd.example/", .whenUntrusted)
        tap("https://example.com/guide", .whenUntrusted)
        tap(SamplePhoneNumber.link, .always)
        asked.first?.open()
        asked.last?.cancel()
        return [
            Written(.notice, "asked punycode=false userInfo=false"),
            Written(.notice, "asked punycode=true userInfo=false"),
            Written(.info, "opened asked=false"),
            Written(.warning, "refused"),
            Written(.info, "opened asked=true"),
            Written(.info, "cancelled")
        ]
    }
}
