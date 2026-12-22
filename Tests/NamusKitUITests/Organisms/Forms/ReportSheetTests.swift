import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The kit's one report presenter, `reportSheet(isPresented:)` and `reportSheet(item:)`.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ReportSheetTests {
    typealias Written = LogCoverageTests.Written

    static let reasons = [
        ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam")),
        ReportForm.Reason(id: "other", title: Text(verbatim: "Something else"), requiresDetails: true)
    ]

    static func content(title: Text?, canClose: Bool = true) -> ReportSheetContent {
        ReportSheetContent(
            title: title,
            question: Text(verbatim: "Why are you reporting this?"),
            reasons: reasons,
            canClose: canClose,
            close: { _ in },
            send: { _, _ in }
        )
    }

    /// The example pages drew their own report sheet, which could be closed or swiped away while a report sent and
    /// wasn't on the kit's sheet surface.
    @Test("Every report form in a sheet is the kit's report sheet")
    func onePresenter() throws {
        let allowed: Set<String> = ["Organisms/Forms/ReportForm.swift", "Organisms/Forms/ReportForm+Sheet.swift"]
        let drawsForm = /\bReportForm\s*\(/
        let others = try KitSources.files(withExtension: "swift").filter { file in
            !allowed.contains(file.path) && !file.path.hasSuffix("Samples.swift")
                && KitSources.code(of: file.text).contains(drawsForm)
        }
        #expect(others.map(\.path).isEmpty, "draw the form through reportSheet(isPresented:) or reportSheet(item:)")
    }

    @Test("While a report sends, its sheet can't be closed. Once it ends, it can, however it ended")
    func closing() {
        for ending in [AwaitedWork.Ending.went, .failed, .cancelled] {
            var state = ReportSheetState()
            #expect(state.canClose, "nothing sent yet")
            state.startSending()
            #expect(!state.canClose, "no closing while it sends")
            state.endSending(ending, isShown: true)
            #expect(state.canClose, "closing once it \(ending)")
        }
    }

    @Test("A failure is the form's to say while it shows, the alert's once the sheet's gone, and no one's if cancelled")
    func failures() {
        var shown = ReportSheetState()
        shown.startSending()
        shown.endSending(.failed, isShown: true)
        #expect(!shown.hasFailed, "the form says it")
        #expect(shown.report == .notSent, "to send again")
        var gone = ReportSheetState()
        gone.startSending()
        gone.endSending(.failed, isShown: false)
        #expect(gone.hasFailed, "the alert says it")
        var cancelled = ReportSheetState()
        cancelled.startSending()
        cancelled.endSending(.cancelled, isShown: false)
        #expect(!cancelled.hasFailed)
        #expect(cancelled.report == .notSent)
    }

    @Test("Sending marks the report sending while the app's work runs, then sent, and hands a failure to the form")
    func sending() async throws {
        let state = HeldValue(ReportSheetState())
        let gate = LoadGate()
        let send = Task { @MainActor in
            try await ReportSheetLook.send(state: state.binding, isShown: { true }, report: {
                await gate.load()
            })
        }
        await settle()
        #expect(gate.started == 1)
        #expect(state.value.report == .sending)
        #expect(!state.value.canClose)
        gate.open()
        try await send.value
        #expect(state.value.report == .sent)
        await #expect(throws: FakeReportFailure.self) {
            try await ReportSheetLook.send(state: state.binding, isShown: { true }, report: {
                throw FakeReportFailure.offline
            })
        }
        #expect(state.value.report == .notSent, "the form keeps what was chosen, to send again")
        #expect(!state.value.hasFailed, "the form says it")
        await #expect(throws: CancellationError.self) {
            try await ReportSheetLook.send(state: state.binding, isShown: { false }, report: {
                throw CancellationError()
            })
        }
        #expect(!state.value.hasFailed, "the app cancelled it: no one says anything")
    }

    @Test("Closing writes how, and how far the report got, never the reason or the details; a send on its way is kept")
    func closed() {
        let log = ComponentLog()
        let events = ReportFormEvents(log: log.log)
        var state = ReportSheetState()
        state.closing = .closeButton
        ReportSheetLook.closed(&state, events: events)
        #expect(state.closing == nil)
        state.startSending()
        state.endSending(.went, isShown: true)
        state.closing = .escape
        ReportSheetLook.closed(&state, events: events)
        #expect(state.report == .notSent, "a sheet opened again starts over")
        state.startSending()
        ReportSheetLook.closed(&state, events: events)
        #expect(state.report == .sending, "a send on its way is kept")
        #expect(log.written == [
            Written(.info, "closed source=closeButton report=notSent"),
            Written(.info, "closed source=escape report=sent"),
            Written(.info, "closed source=elsewhere report=sending")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == ReportFormEvents.category })
    }

    @Test("The content is a container VoiceOver's escape closes, drawn in both directions, with and without a title")
    func content() throws {
        let applied = AppliedAccessibilityReading.values(in: Self.content(title: nil))
        #expect(applied.contains(SheetChromeLook.accessibility))
        try PageChecks.expectDraws(Self.content(title: Text(verbatim: "Report review")))
        try PageChecks.expectDraws(Self.content(title: nil, canClose: false))
    }
}
