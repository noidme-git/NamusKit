import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ReportFormTests {
    static let reasons = [
        ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam")),
        ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile"))
    ]

    static func form(reasons: [ReportForm.Reason] = Self.reasons) -> some View {
        let title = Text(verbatim: "Why are you reporting this?")
        return ReportForm(title, reasons: reasons) { _, _ in }
            .frame(width: 360, height: 640)
    }

    /// Details were asked for on every reason or none: a form whose "Something else" needs a word or two had to ask
    /// for them on "Spam" too.
    @Test("Only a reason that asks for details needs them, and none before a reason is chosen")
    func reasonAsksForDetails() {
        let reasons = [
            ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam")),
            ReportForm.Reason(id: "other", title: Text(verbatim: "Something else"), requiresDetails: true)
        ]
        #expect(!ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam")).requiresDetails, "not by default")
        #expect(ReportFormLook.requiresDetails(reasonID: "other", in: reasons))
        #expect(!ReportFormLook.requiresDetails(reasonID: "spam", in: reasons))
        #expect(!ReportFormLook.requiresDetails(reasonID: nil, in: reasons), "none before a reason is chosen")
        #expect(!ReportFormLook.requiresDetails(reasonID: "gone", in: reasons), "none for a reason no longer offered")
    }

    @Test("Sending writes the tap, then sends the reason and the details, trimmed, and writes that it went")
    func sends() async throws {
        let log = ComponentLog()
        let events = ReportFormEvents(log: log.log)
        var sent: (String, String)?
        let details = try #require(
            ReportFormLook.detailsToSend("  Uses someone else's photos \n", detailsRequired: false, events: events)
        )
        let outcome = await ReportFormLook.submit(reasonID: "fake", details: details, events: events) { reason, text in
            sent = (reason, text)
        }
        #expect(outcome == .sent)
        #expect(sent?.0 == "fake")
        #expect(sent?.1 == "Uses someone else's photos")
        #expect(log.written == [
            Written(.info, "submitTapped"),
            Written(.debug, "submitting"),
            Written(.info, "submitted")
        ])
        #expect(!log.written.contains { $0.message.contains("photos") || $0.message.contains("fake") })
        #expect(ReportFormLook.detailsToSend("", detailsRequired: false, events: events) == "", "details are optional")
    }

    @Test("Where the app asks for details, a tap without them stops before sending, written at warning")
    func detailsMissing() {
        let log = ComponentLog()
        let events = ReportFormEvents(log: log.log)
        #expect(ReportFormLook.detailsToSend("   ", detailsRequired: true, events: events) == nil)
        #expect(log.written == [Written(.info, "submitTapped"), Written(.warning, "detailsMissing")])
        let stopped = ReportFormLook.step(after: .detailsMissing, from: .editing)
        #expect(stopped == ReportFormStep(phase: .editing, isDetailsMissing: true, announcement: nil))
        #expect(
            ReportFormLook.step(after: .detailsMissing, from: .failed).phase == .failed,
            "never sending, so the form stays open to fix it"
        )
    }

    @Test("Sent shows the thanks and failed keeps the form to send again, each announced; neither says details missing")
    func steps() {
        #expect(ReportFormLook.step(after: .sent, from: .sending)
            == ReportFormStep(phase: .sent, isDetailsMissing: false, announcement: ReportFormLook.sentWords))
        #expect(ReportFormLook.step(after: .failed, from: .sending)
            == ReportFormStep(phase: .failed, isDetailsMissing: false, announcement: ReportFormLook.failedWords))
    }

    @Test("A failure is written at error by its kind, never its words, and the form can send again")
    func failure() async {
        let log = ComponentLog()
        let outcome = await ReportFormLook.submit(
            reasonID: "spam",
            details: "",
            events: ReportFormEvents(log: log.log)
        ) { _, _ in
            throw FakeReportFailure.offline
        }
        #expect(outcome == .failed)
        #expect(log.written.last == Written(.error, "submitFailed error=FakeReportFailure.offline"))
        #expect(ReportFormLook.canSend(reasonID: "spam", phase: .failed))
        #expect(!ReportFormLook.canSend(reasonID: nil, phase: .editing), "a reason first")
        #expect(!ReportFormLook.canSend(reasonID: "spam", phase: .sending), "once at a time")
    }

    /// A send the app cancelled, as when it gave up on its own request, was written at error and said "Couldn't send
    /// your report".
    @Test("A send the app cancelled goes back to the form, announcing nothing and writing no failure")
    func cancelled() async {
        let log = ComponentLog()
        let outcome = await ReportFormLook.submit(
            reasonID: "spam",
            details: "",
            events: ReportFormEvents(log: log.log)
        ) { _, _ in
            throw CancellationError()
        }
        #expect(outcome == .cancelled)
        #expect(log.written == [Written(.debug, "submitting")])
        let step = ReportFormLook.step(after: .cancelled, from: .sending)
        #expect(step == ReportFormStep(phase: .editing, isDetailsMissing: false, announcement: nil))
        #expect(ReportFormLook.canSend(reasonID: "spam", phase: step.phase), "it can send again")
    }

    @Test("What happened is announced in the kit's words, in the app's language; a stop shows under the details")
    func announcements() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let locale = Locale(identifier: "en_IN")
        for outcome in [ReportFormLook.Outcome.sent, .failed, .cancelled, .detailsMissing] {
            ReportFormLook.announce(ReportFormLook.step(after: outcome, from: .editing), in: locale, through: announcer)
        }
        #expect(heard.words == ["Thanks for letting us know.", "Couldn't send your report. Try again."])
        #expect(ReportFormLook.detailsError(isMissing: true)?.reason == .missing)
        #expect(ReportFormLook.detailsError(isMissing: false) == nil)
    }

    @Test("It writes that it showed, at notice")
    func shown() {
        let log = ComponentLog()
        _ = Stage(Self.form().log(log.log))
        #expect(log.written.contains(Written(.notice, "shown reasons=2")))
    }

    @Test("VoiceOver reads the reasons as a group named by the title, then the details field and the button")
    func reading() {
        let applied = AppliedAccessibilityReading.values(in: Self.form())
        #expect(applied.contains(ChoiceGroupLook.accessibility(title: Text(verbatim: "Why are you reporting this?"))))
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: true)))
    }

    /// While the app sent a report the form only dimmed: no spinner and no "In progress", so a person on a slow
    /// network couldn't tell sending from stuck, and VoiceOver said nothing until the thanks or the failure.
    @Test("Send Report sits on the screen's action bar, which waits, reading In progress, while the app sends")
    func bar() {
        let ready = AppliedAccessibilityReading.values(in: Self.form())
        #expect(ready.contains(ActionBarLook.accessibility))
        #expect(!ready.contains(ButtonLoadingLook.accessibility(isLoading: true)))
        let sending = ReportForm(
            title: Text(verbatim: "Why are you reporting this?"),
            reasons: Self.reasons,
            submit: { _, _ in },
            phase: .sending
        )
        .frame(width: 360, height: 640)
        let waiting = AppliedAccessibilityReading.values(in: sending)
        #expect(waiting.contains(ActionBarLook.accessibility))
        #expect(waiting.contains(ButtonLoadingLook.accessibility(isLoading: true)))
        #expect(AccessibilityWords(ButtonLoadingLook.accessibility(isLoading: true)).value == "In progress")
    }

    @Test("Each form takes its title as a key, a resource, a string or a Text, the name of its group of reasons")
    func titleForms() {
        let resource = LocalizedStringResource("Why report this?", bundle: #bundle)
        let forms = [
            AnyView(ReportForm(resource, reasons: Self.reasons) { _, _ in }),
            AnyView(ReportForm(String("Why report this?"), reasons: Self.reasons) { _, _ in })
        ]
        for form in forms {
            let applied = AppliedAccessibilityReading.values(in: form.frame(width: 360, height: 640))
            #expect(applied.contains { $0.element == .container && AccessibilityWords($0).label == "Why report this?" })
        }
    }

    @Test(
        "It draws inside its frame, from the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Drawn dark, where no surface casts a shadow: its bar along the bottom edge reaches past it, as the system's
        // bars do, and in light its shadow with it where the theme raises bars, as PermissionPrompt's does.
        try ComponentDirection.expectDraws(
            Self.form().environment(\.colorScheme, .dark),
            width: 360,
            height: 640,
            family: family,
            direction: direction
        )
        let probe = ReportForm(
            Text(verbatim: "Report"),
            reasons: [ReportForm.Reason(id: "a", title: ComponentDirection.probe(ComponentDirection.red))]
        ) { _, _ in }
        .frame(width: 360, height: 480)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: probe,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Its title and a reason in each script show whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // As tall as a phone; under the largest text, tall enough to show the form whole above its bar, where on a
        // phone it scrolls.
        let height: CGFloat = textSize.isAccessibilitySize ? 2_000 : 900
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ReportForm(title, reasons: Self.reasons) { _, _ in }
                .frame(height: height)
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ReportForm(Text(verbatim: "Report"), reasons: [ReportForm.Reason(id: "a", title: title)]) { _, _ in }
                .frame(height: height)
        }
    }
}

/// A failure the app's send throws, as a network call does: declared at the top level, so the log names it by its type
/// and case alone.
enum FakeReportFailure: Error {
    case offline
}
