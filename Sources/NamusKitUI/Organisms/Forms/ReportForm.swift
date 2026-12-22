import NamusKitCore
import SwiftUI

/// The form that reports a person, a listing or a message: why, chosen from the app's reasons, anything else to say,
/// and a button that sends it, on the bar along the screen's bottom.
///
/// The app passes its reasons and its way of sending; the form keeps what's chosen and written. A reason must be chosen
/// before it sends, and where the chosen reason asks for details (``Reason/requiresDetails``), they must be written
/// too: sending without them is stopped with an error under the field, which choosing another reason clears. While it
/// sends, the form can't be changed and its button shows a spinner and waits; once sent, the form gives way to the
/// kit's thanks, and VoiceOver announces it; if sending fails, it says so under the details and keeps what the person
/// chose and wrote, to send again. The app's send runs to its end even where the form goes first, and a send the app
/// cancels, by throwing `CancellationError`, isn't a failure: the form goes back to being filled in and says nothing of
/// it.
///
/// ```swift
/// ReportForm("Why are you reporting this profile?", reasons: [
///     ReportForm.Reason(id: "fake", title: Text("Fake profile")),
///     ReportForm.Reason(id: "abuse", title: Text("Abusive messages")),
///     ReportForm.Reason(id: "other", title: Text("Something else"), requiresDetails: true),
/// ]) { reason, details in
///     try await reports.send(profile: profile.id, reason: reason, details: details)
/// }
/// ```
///
/// - States: choosing; writing details; details missing, where the chosen reason asks for them; sending; sent; failed.
/// - Interactions: a tap on a reason chooses it; typing details; the send button.
///
/// VoiceOver reads the reasons as a group named by the title, each a button heard as selected while it's chosen, then
/// the details field by its label, then the button, with "In progress" as its value while it sends, which it
/// announces; it announces a send that went or failed. Every part starts at the leading edge, so it mirrors in
/// right-to-left languages, and the form scrolls where it's longer than its space, with the button kept in view under
/// it, on the bar along the screen's bottom. It takes its spacing from the theme, and its bar's from
/// ``ActionBarTokens``.
///
/// It writes to the log under "ui.report-form": at notice how many reasons it shows; at info the send tapped and sent;
/// at debug sending; at warning details missing; at error a failed send, by the error's kind; a send the app cancelled
/// writes nothing. Never the reason chosen or the details. Its reasons write each choice under "ui.choice-group",
/// its field its own under "ui.form-field", and its bar its own under "ui.action-bar".
///
/// Don't use it to block or mute: those are actions of their own, with their own confirmation.
///
/// - Made of: a ``ChoiceGroup`` of the reasons, a ``FormField`` for the details, words in text roles, and an
///   ``ActionBar`` with its one action; an ``IconTile`` with the thanks once sent.
/// - Used by: `reportSheet(item:title:question:reasons:report:)`, and an app's own report screens.
public struct ReportForm: View {
    /// One reason a person may report something for, such as "Fake profile" or "Spam".
    public struct Reason: Sendable, Equatable, Identifiable {
        /// The reason's identifier, which the app's send receives. The kit's logs never write it.
        public var id: String
        /// What the reason says.
        public var title: Text
        /// Whether a report for this reason needs details written as well, such as "Something else". Not by default.
        public var requiresDetails: Bool

        /// Creates a reason.
        ///
        /// - Parameters:
        ///   - id: The reason's identifier, unique among the form's reasons.
        ///   - title: What it says, such as "Fake profile".
        ///   - requiresDetails: Whether a report for it needs details written as well; not by default.
        public init(id: String, title: Text, requiresDetails: Bool = false) {
            self.id = id
            self.title = title
            self.requiresDetails = requiresDetails
        }
    }

    private let title: Text
    private let reasons: [Reason]
    private let submit: @MainActor (String, String) async throws -> Void

    /// Creates a report form, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the person is asked, such as "Why are you reporting this profile?".
    ///   - reasons: The reasons they may choose from, in order, each saying whether it needs details written as well.
    ///   - submit: How the app sends the report: the chosen reason's identifier and the details, without the spaces
    ///     around them. Throw where it fails, and the form says so, or `CancellationError` where the app stopped it
    ///     itself, which isn't a failure.
    public init(
        _ titleKey: LocalizedStringKey,
        reasons: [Reason],
        submit: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void
    ) {
        self.init(Text(titleKey), reasons: reasons, submit: submit)
    }

    /// Creates a report form, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        reasons: [Reason],
        submit: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void
    ) {
        self.init(Text(titleResource), reasons: reasons, submit: submit)
    }

    /// Creates a report form, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        reasons: [Reason],
        submit: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void
    ) {
        self.init(Text(title), reasons: reasons, submit: submit)
    }

    /// Creates a report form, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        reasons: [Reason],
        submit: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void
    ) {
        self.init(title: title, reasons: reasons, submit: submit, phase: .editing)
    }

    /// The form titled `title`, as the public initialisers make it, already at `phase`.
    init(
        title: Text,
        reasons: [Reason],
        submit: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void,
        phase: ReportFormPhase
    ) {
        self.title = title
        self.reasons = reasons
        self.submit = submit
        _phase = State(initialValue: phase)
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var reasonID: String?
    @State private var details = ""
    /// Where the form is: being filled in, sending, sent or failed. While it sends, the bar's button waits.
    @State private var phase: ReportFormPhase
    @State private var isDetailsMissing = false
    /// The app's send under way, or ended and not yet told; nil while none is.
    @State private var sending: Task<ReportFormLook.Outcome, Never>?

    /// The form, or the thanks once it's sent.
    public var body: some View {
        Group {
            if phase == .sent {
                VStack(spacing: theme.spacing.medium) {
                    IconTile(Icon(systemImage: "checkmark", textStyle: .largeTitle), fill: .success, in: .circle)
                        .viewAccessibility(.hidden)
                    Text(ReportFormLook.sentWords)
                        .textRole(.headline)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(theme.spacing.large)
            } else {
                form
            }
        }
        .onAppear {
            ReportFormEvents(log: log).shown(reasonCount: reasons.count)
        }
        .onOutcome(of: $sending) { outcome in
            show(ReportFormLook.step(after: outcome, from: .sending))
        }
    }

    /// The reasons and the details, which can't be changed while the report sends, over the bar with the button.
    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                ChoiceGroup(title, options: reasons, selection: $reasonID) { reason in
                    reason.title
                        .textRole(.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                FormField(
                    ReportFormLook.detailsWords,
                    text: $details,
                    error: ReportFormLook.detailsError(isMissing: isDetailsMissing),
                    isRequired: ReportFormLook.requiresDetails(reasonID: reasonID, in: reasons),
                    axis: .vertical
                )
                if phase == .failed {
                    Text(ReportFormLook.failedWords)
                        .textRole(.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(theme.spacing.large)
        }
        .disabled(phase == .sending)
        .safeAreaInset(edge: .bottom) {
            ActionBar(
                isLoading: phase == .sending,
                primary: BarAction(
                    ReportFormLook.sendWords,
                    isEnabled: ReportFormLook.canSend(reasonID: reasonID, phase: phase)
                ) {
                    send()
                }
            )
        }
        .onChange(of: details) {
            isDetailsMissing = false
        }
        .onChange(of: reasonID) {
            isDetailsMissing = false
        }
    }

    /// Sends the report through the app, to its end whatever becomes of the form (``AwaitedWork/start(_:)``), and,
    /// while the form is there, shows and announces how it went; with details missing, says so without starting to
    /// send.
    private func send() {
        guard let reasonID, ReportFormLook.canSend(reasonID: reasonID, phase: phase) else { return }
        let events = ReportFormEvents(log: log)
        let toSend = ReportFormLook.detailsToSend(
            details,
            detailsRequired: ReportFormLook.requiresDetails(reasonID: reasonID, in: reasons),
            events: events
        )
        guard let toSend else {
            show(ReportFormLook.step(after: .detailsMissing, from: phase))
            return
        }
        phase = .sending
        let submit = submit
        sending = AwaitedWork.start {
            await ReportFormLook.submit(reasonID: reasonID, details: toSend, events: events, submit: submit)
        }
    }

    /// Shows `step`: the form's phase, whether its details field says they're missing, and what VoiceOver hears.
    private func show(_ step: ReportFormStep) {
        phase = step.phase
        isDetailsMissing = step.isDetailsMissing
        ReportFormLook.announce(step, in: locale, through: announcer)
    }
}

#Preview("Report form") {
    ThemesPreview {
        ReportForm(Text(verbatim: "Why are you reporting this?"), reasons: [
            ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam")),
            ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile")),
            ReportForm.Reason(id: "other", title: Text(verbatim: "Something else"), requiresDetails: true)
        ]) { _, _ in
        }
        .frame(width: 340, height: 560)
    }
}
