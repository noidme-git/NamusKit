import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ReportFormTests {
    typealias Written = LogCoverageTests.Written

    static let reasons = [
        ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam")),
        ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile"))
    ]

    static func form(detailsRequired: Bool = false) -> some View {
        let title = Text(verbatim: "Why are you reporting this?")
        return ReportForm(title, reasons: reasons, detailsRequired: detailsRequired) { _, _ in }
            .frame(width: 360, height: 640)
    }

    @Test("Sending writes the tap, then sends the reason and the details, trimmed, and writes that it went")
    func sends() async {
        let log = ComponentLog()
        var sent: (String, String)?
        let outcome = await ReportFormLook.send(
            reasonID: "fake",
            details: "  Uses someone else's photos \n",
            detailsRequired: false,
            events: ReportFormEvents(log: log.log)
        ) { reason, details in
            sent = (reason, details)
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
    }

    @Test("Where the app asks for details, sending without them is stopped, written at warning, and sends nothing")
    func detailsMissing() async {
        let log = ComponentLog()
        var calls = 0
        let outcome = await ReportFormLook.send(
            reasonID: "spam",
            details: "   ",
            detailsRequired: true,
            events: ReportFormEvents(log: log.log)
        ) { _, _ in
            calls += 1
        }
        #expect(outcome == .detailsMissing)
        #expect(calls == 0)
        #expect(log.written == [Written(.info, "submitTapped"), Written(.warning, "detailsMissing")])
    }

    @Test("A failure is written at error by its kind, never its words, and the form can send again")
    func failure() async {
        let log = ComponentLog()
        let outcome = await ReportFormLook.send(
            reasonID: "spam",
            details: "",
            detailsRequired: false,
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

    @Test("What happened is announced in the kit's words, in the app's language; a stop shows under the details")
    func announcements() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let locale = Locale(identifier: "en_IN")
        ReportFormLook.announce(.sent, in: locale, through: announcer)
        ReportFormLook.announce(.failed, in: locale, through: announcer)
        ReportFormLook.announce(.detailsMissing, in: locale, through: announcer)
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

    @Test(
        "It draws inside its frame, from the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(Self.form(), width: 360, height: 640, family: family, direction: direction)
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
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ReportForm(title, reasons: Self.reasons) { _, _ in }
                .frame(height: 900)
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            ReportForm(Text(verbatim: "Report"), reasons: [ReportForm.Reason(id: "a", title: title)]) { _, _ in }
                .frame(height: 900)
        }
    }
}

/// A failure the app's send throws, as a network call does: declared at the top level, so the log names it by its type
/// and case alone.
enum FakeReportFailure: Error {
    case offline
}
