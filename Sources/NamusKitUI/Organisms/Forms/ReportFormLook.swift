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

/// What sending a report does, and what a person sees and hears of it.
enum ReportFormLook {
    /// What came of a person sending the form.
    enum Outcome: Sendable, Hashable {
        /// The app sent it.
        case sent
        /// The app asks for details and none were written: nothing was sent.
        case detailsMissing
        /// The app's send failed.
        case failed
    }

    /// Whether the form can be sent: once a reason is chosen, and not while it's sending or once it's sent.
    static func canSend(reasonID: String?, phase: ReportFormPhase) -> Bool {
        reasonID != nil && (phase == .editing || phase == .failed)
    }

    /// What sending does: writes the tap; where the app asks for details and there are none, writes that and stops;
    /// else sends the reason and the details, without the spaces around them, through `submit`, and writes how it went.
    /// Never writes the reason or the details.
    @MainActor
    static func send(
        reasonID: String,
        details: String,
        detailsRequired: Bool,
        events: ReportFormEvents,
        submit: @MainActor (String, String) async throws -> Void
    ) async -> Outcome {
        events.submitTapped()
        let details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        if detailsRequired, details.isEmpty {
            events.detailsMissing()
            return .detailsMissing
        }
        events.submitting()
        do {
            try await submit(reasonID, details)
            events.submitted()
            return .sent
        } catch {
            events.submitFailed(error)
            return .failed
        }
    }

    /// Tells VoiceOver what came of sending, in `locale`, through `announcer`: sent, or failed. Details missing shows
    /// as the details field's own error, which the field reads.
    @MainActor
    static func announce(_ outcome: Outcome, in locale: Locale, through announcer: Announcer) {
        let words: LocalizedStringResource? = switch outcome {
        case .sent: sentWords
        case .failed: failedWords
        case .detailsMissing: nil
        }
        guard var words else { return }
        words.locale = locale
        announcer.announce(String(localized: words))
    }

    /// The details field's error while the app asks for details and none were written; nil otherwise.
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

    /// "Send report": the form's button.
    static var sendWords: LocalizedStringResource {
        LocalizedStringResource(
            "Send report",
            bundle: #bundle,
            comment: "The button at the end of a form that reports a person or a listing, which sends the report."
        )
    }

    /// "Add details to send your report.": the details field's error where the app asks for details.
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
/// tapped, sending, sent, details missing and a failure by its kind. Never the reason chosen or the details.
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

    /// The app asks for details and none were written, so nothing was sent.
    func detailsMissing() {
        log.warning("detailsMissing")
    }

    /// The app's send failed with `error`, written by its kind only.
    func submitFailed(_ error: any Error) {
        log.error("submitFailed error=\(error)")
    }
}
