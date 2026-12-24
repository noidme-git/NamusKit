import NamusKitCore
import SwiftUI

/// Where a report form is: being filled in, sending, sent, or back after a send failed.
enum ReportFormPhase: Sendable, Hashable, CaseIterable {
    /// A person is choosing a reason and writing details.
    case editing
    /// The app is sending the report.
    case sending
    /// The app sent it.
    case sent
    /// The send failed; the form is as it was, to send again.
    case failed
}

/// Where a report form goes once a person sent it: the phase it's in, whether the details field says they're missing,
/// and what VoiceOver announces, if anything.
struct ReportFormStep: Equatable {
    /// The phase the form is in.
    let phase: ReportFormPhase
    /// Whether the details field says details are needed.
    let isDetailsMissing: Bool
    /// What VoiceOver announces; nil where the form's own words say it, as the details field's error does.
    let announcement: LocalizedStringResource?
}

/// What sending a report does, and what a person sees and hears of it.
enum ReportFormLook {
    /// What came of a person sending the form.
    enum Outcome: Sendable, Hashable {
        /// The app sent it.
        case sent
        /// The chosen reason asks for details and none were written: nothing was sent.
        case detailsMissing
        /// The app's send failed.
        case failed
        /// The app cancelled its own send (``AwaitedWork/wasCancelled(_:)``): no failure, and nothing is said of it.
        case cancelled
    }

    /// Whether details must be written before the form sends: the chosen reason, the one of `reasons` with the
    /// identifier `reasonID`, asks for them. Never before a reason is chosen.
    static func requiresDetails(reasonID: String?, in reasons: [ReportForm.Reason]) -> Bool {
        guard let reasonID else { return false }
        return reasons.first { $0.id == reasonID }?.requiresDetails ?? false
    }

    /// Whether the form can be sent: once a reason is chosen, and not while it's sending or once it's sent.
    static func canSend(reasonID: String?, phase: ReportFormPhase) -> Bool {
        reasonID != nil && (phase == .editing || phase == .failed)
    }

    /// What a tap on send does before anything is sent: writes the tap, and gives the details to send, without the
    /// spaces around them; where details are required and there are none, writes that and gives nil, so the form
    /// stops where it is, without starting to send. Never writes the details.
    static func detailsToSend(_ details: String, detailsRequired: Bool, events: ReportFormEvents) -> String? {
        events.submitTapped()
        let details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !detailsRequired || !details.isEmpty else {
            events.detailsMissing()
            return nil
        }
        return details
    }

    /// What sending does, once the details are there: sends the reason and the details through `submit`, and writes
    /// how it went: sent, or failed; a send the app cancelled writes nothing (``AwaitedWork/ending(of:failed:)``).
    /// Never writes the reason or the details.
    @MainActor
    static func submit(
        reasonID: String,
        details: String,
        events: ReportFormEvents,
        submit: @MainActor (String, String) async throws -> Void
    ) async -> Outcome {
        events.submitting()
        let ending = await AwaitedWork.ending(
            of: { try await submit(reasonID, details) },
            failed: { error in events.submitFailed(error) }
        )
        switch ending {
        case .went:
            events.submitted()
            return .sent
        case .failed:
            return .failed
        case .cancelled:
            return .cancelled
        }
    }

    /// Where the form goes once a send came out as `outcome`, from `phase`, where it was when the person tapped send:
    /// sent, with the thanks announced; failed, with the failure announced, to send again; cancelled by the app, back
    /// to being filled in, announcing nothing; or, with details missing, where it was, its details field saying so,
    /// which the field reads, so nothing is announced.
    static func step(after outcome: Outcome, from phase: ReportFormPhase) -> ReportFormStep {
        switch outcome {
        case .sent: ReportFormStep(phase: .sent, isDetailsMissing: false, announcement: sentWords)
        case .failed: ReportFormStep(phase: .failed, isDetailsMissing: false, announcement: failedWords)
        case .cancelled: ReportFormStep(phase: .editing, isDetailsMissing: false, announcement: nil)
        case .detailsMissing: ReportFormStep(phase: phase, isDetailsMissing: true, announcement: nil)
        }
    }

    /// Tells VoiceOver what `step` announces, in `locale`, through `announcer`, which resolves the kit's words;
    /// nothing where it announces nothing.
    @MainActor
    static func announce(_ step: ReportFormStep, in locale: Locale, through announcer: Announcer) {
        guard let words = step.announcement else { return }
        announcer.announce(words, in: locale)
    }

    /// The details field's error while the chosen reason asks for details and none were written; nil otherwise.
    static func detailsError(isMissing: Bool) -> ValidationMessage? {
        isMissing ? ValidationMessage(missingWords, reason: .missing) : nil
    }

    /// "Details": the field for what else a person wants to say.
    static var detailsWords: LocalizedStringResource {
        LocalizedStringResource(
            "Details",
            bundle: #bundle,
            comment: """
                The field under the reasons in a form that reports a person or a listing, for anything else to say.
                """
        )
    }

    /// "Send Report": the form's button.
    static var sendWords: LocalizedStringResource {
        LocalizedStringResource(
            "Send Report",
            bundle: #bundle,
            comment: "The button at the end of a form that reports a person or a listing, which sends the report."
        )
    }

    /// "Add details to send your report.": the details field's error where the chosen reason asks for details.
    static var missingWords: LocalizedStringResource {
        LocalizedStringResource(
            "Add details to send your report.",
            bundle: #bundle,
            comment: """
                Under the details field of a form that reports a person or a listing, when the app asks for details \
                and the person tried to send it without any.
                """
        )
    }

    /// "Thanks for letting us know.": what the form shows, and VoiceOver hears, once it's sent.
    static var sentWords: LocalizedStringResource {
        LocalizedStringResource(
            "Thanks for letting us know.",
            bundle: #bundle,
            comment: """
                Shown in place of a form that reports a person or a listing once the report is sent, and announced by \
                VoiceOver.
                """
        )
    }

    /// "Couldn't send your report. Try again.": what the form shows, and VoiceOver hears, when sending failed.
    static var failedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't send your report. Try again.",
            bundle: #bundle,
            comment: """
                Shown above the button of a form that reports a person or a listing when sending it failed, and \
                announced by VoiceOver; the form keeps what the person chose and wrote.
                """
        )
    }
}

/// What a report form writes to the log, under "ui.report-form": that it showed, with how many reasons; the send
/// tapped, sending, sent, details missing and a failure by its kind; and, from the kit's report sheet, how the sheet
/// closed and how far the report got. Never the reason chosen or the details.
struct ReportFormEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.report-form"

    /// Events written to `log`, under the form's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The form showed, with `reasonCount` reasons.
    func shown(reasonCount: Int) {
        log.notice("shown reasons=\(reasonCount)")
    }

    /// A person tapped the send button.
    func submitTapped() {
        log.info("submitTapped")
    }

    /// The app is sending the report.
    func submitting() {
        log.debug("submitting")
    }

    /// The app sent the report.
    func submitted() {
        log.info("submitted")
    }

    /// The chosen reason asks for details and none were written, so nothing was sent.
    func detailsMissing() {
        log.warning("detailsMissing")
    }

    /// The app's send failed with `error`, written by its kind only.
    func submitFailed(_ error: any Error) {
        log.error("submitFailed error=\(error)")
    }

    /// The kit's report sheet closed, by `source`, with the report as far as `report`.
    func closed(source: SheetCloseSource, report: ReportSheetState.Report) {
        log.info("closed source=\(name: source) report=\(name: report)")
    }
}
