import NamusKitCore
import SwiftUI

/// The menu on a person's profile, or a conversation with them, that keeps the person using the app safe: report them,
/// through the kit's ``ReportForm`` in a sheet on the theme's ``SurfaceRole/sheet`` surface, and block them, once they
/// confirm; with the app's own actions, such as hiding the profile or ending a match, above them.
///
/// The kit owns the two actions every app with people in it needs, in the same words everywhere: "Report…" opens the
/// report form with the app's reasons, and "Block" asks first, in a dialog naming the person, with what blocking does
/// in the app's words, and Cancel. The app passes its other actions as buttons, each with its own words and, where it
/// can't be undone, its own confirmation. While the app blocks, Block takes no taps, so a person blocks once, and the
/// block runs to its end even where the menu goes first; while a report sends, its sheet stays open until the app
/// answers. A report that fails while its form shows is said in the
/// form, which keeps what the person chose and wrote; a block that fails, or a report that fails once its sheet has
/// gone, is said in an alert. Either way the person can try again.
///
/// ```swift
/// .toolbar {
///     SafetyMenu(
///         name: profile.name,
///         reasons: reportReasons,
///         reportQuestion: Text("Why are you reporting \(profile.name)?"),
///         blockMessage: Text("They won't be able to find your profile or message you."),
///         report: { reason, details in try await safety.report(profile.id, reason: reason, details: details) },
///         block: { try await safety.block(profile.id) }
///     ) {
///         Button("Hide profile", systemImage: "eye.slash") { profiles.hide(profile.id) }
///     }
/// }
/// ```
///
/// - States: closed, open, reporting, sending a report, confirming a block, blocking, failed.
/// - Interactions: a tap opens the menu; choosing an action; sending or leaving the report; confirming or cancelling
///   a block.
///
/// VoiceOver hears the menu as a button named "More options", and its items by their names, Block as destructive; the
/// block dialog reads its question, what blocking does, and its buttons; a failure is an alert it reads. The menu's
/// button takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring under a keyboard. It
/// mirrors in right-to-left languages.
///
/// It writes to the log under "ui.safety-menu": at info each action chosen, a block confirmed, a block cancelled, a
/// report left with nothing sent or on its way, and each completed, by the action's name; at error an action that
/// failed, by its name and the error's kind. Never the person's name, the reason or the details. Its report form
/// writes its own under "ui.report-form".
///
/// Don't use it for everyday actions, such as sharing a profile: those belong in the screen's toolbar or menu.
///
/// - Made of: the kit's ellipsis button that opens a `Menu`, the app's buttons, a ``ReportForm`` in a sheet, a
///   confirmation dialog and an alert.
/// - Used by: an app's profile screens and conversations with people.
public struct SafetyMenu<More: View>: View {
    private let name: String
    private let reasons: [ReportForm.Reason]
    private let reportQuestion: Text
    private let detailsRequired: Bool
    private let blockMessage: Text?
    private let report: @MainActor (String, String) async throws -> Void
    private let block: (@MainActor () async throws -> Void)?
    private let more: More

    /// Creates a safety menu with the app's own actions above the kit's.
    ///
    /// - Parameters:
    ///   - name: The person's name, as the block dialog's question names them: "Block Asha?".
    ///   - reasons: The reasons the report form offers.
    ///   - reportQuestion: The report form's title, such as "Why are you reporting Asha?".
    ///   - detailsRequired: Whether a report needs details written as well as a reason; not by default.
    ///   - blockMessage: What blocking does, in the app's words, under the block dialog's question; none by default.
    ///   - report: How the app sends a report: the chosen reason's identifier and the details, trimmed. Throw to say
    ///     it failed, and the form keeps what the person chose and wrote.
    ///   - block: How the app blocks the person; throw to say it failed. Nil leaves Block out, such as once they're
    ///     blocked, when the app offers its own way to unblock them. Nil by default.
    ///   - more: The app's own actions, as buttons, shown above the kit's.
    public init(
        name: String,
        reasons: [ReportForm.Reason],
        reportQuestion: Text,
        detailsRequired: Bool = false,
        blockMessage: Text? = nil,
        report: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void,
        block: (@MainActor () async throws -> Void)? = nil,
        @ViewBuilder more: () -> More
    ) {
        self.name = name
        self.reasons = reasons
        self.reportQuestion = reportQuestion
        self.detailsRequired = detailsRequired
        self.blockMessage = blockMessage
        self.report = report
        self.block = block
        self.more = more()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// Where the report and a block stand, and whether the alert says one failed.
    @State private var state = SafetyMenuState()
    /// The app's block under way, or ended and not yet told; nil while none is.
    @State private var blocking: Task<AwaitedWork.Ending, Never>?
    @State private var isConfirmingBlock = false

    /// The menu's button.
    public var body: some View {
        let events = SafetyMenuEvents(log: log)
        OverflowMenu {
            more
            if More.self != EmptyView.self {
                Divider()
            }
            ForEach(SafetyMenuLook.actions(canBlock: block != nil), id: \.self) { action in
                Button(role: action == .block ? .destructive : nil) {
                    choose(action, events: events)
                } label: {
                    Label {
                        Text(SafetyMenuLook.title(of: action))
                    } icon: {
                        Image(systemName: SafetyMenuLook.systemImage(of: action))
                    }
                }
                .disabled(!SafetyMenuLook.isEnabled(action, in: state))
            }
        }
        .viewAccessibility(SafetyMenuLook.labelAccessibility)
        .sheet(
            isPresented: $state.isReporting,
            onDismiss: { SafetyMenuLook.reportDismissed(state, events: events) },
            content: { reportSheet(events: events) }
        )
        .confirmationDialog(
            Text(SafetyMenuLook.blockQuestion(name: name)),
            isPresented: $isConfirmingBlock,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                events.confirmed(.block)
                startBlocking(events: events)
            } label: {
                Text(SafetyMenuLook.blockWords)
            }
            Button(role: .cancel) {
                events.cancelled(.block)
            } label: {
                Text(KitWords.cancel)
            }
        } message: {
            if let blockMessage {
                blockMessage
            }
        }
        .alert(Text(KitWords.couldNotDoThat), isPresented: $state.hasFailed) {}
        .onOutcome(of: $blocking) { ending in
            state.endBlocking(ending)
        }
    }

    /// The report form, in a sheet the person closes once it's sent or to leave it, but not while it sends.
    private func reportSheet(events: SafetyMenuEvents) -> some View {
        NavigationStack {
            ReportForm(reportQuestion, reasons: reasons, detailsRequired: detailsRequired) { reasonID, details in
                try await SafetyMenuLook.send(
                    reasonID: reasonID,
                    details: details,
                    state: $state,
                    events: events,
                    report: report
                )
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        state.isReporting = false
                    } label: {
                        Text(KitWords.close)
                    }
                    .disabled(!state.canCloseReport)
                }
            }
        }
        .interactiveDismissDisabled(!state.canCloseReport)
        .sheetSurface()
    }

    /// What choosing `action` does: reporting opens the form; blocking asks first.
    private func choose(_ action: SafetyMenuLook.Action, events: SafetyMenuEvents) {
        switch SafetyMenuLook.choose(action, events: events) {
        case .showForm:
            state.openReport()
        case .confirm:
            isConfirmingBlock = true
        }
    }

    /// Blocks the person through the app, once at a time, to its end whatever becomes of the menu
    /// (``AwaitedWork/start(_:)``); one that fails shows the menu's alert.
    private func startBlocking(events: SafetyMenuEvents) {
        guard let block, state.startBlocking() else { return }
        blocking = AwaitedWork.start {
            await SafetyMenuLook.block(events: events, perform: block)
        }
    }
}

extension SafetyMenu where More == EmptyView {
    /// Creates a safety menu with the kit's actions alone: report, and block where the app can.
    ///
    /// - Parameters:
    ///   - name: The person's name, as the block dialog's question names them: "Block Asha?".
    ///   - reasons: The reasons the report form offers.
    ///   - reportQuestion: The report form's title, such as "Why are you reporting Asha?".
    ///   - detailsRequired: Whether a report needs details written as well as a reason; not by default.
    ///   - blockMessage: What blocking does, in the app's words, under the block dialog's question; none by default.
    ///   - report: How the app sends a report; throw to say it failed.
    ///   - block: How the app blocks the person; throw to say it failed. Nil leaves Block out. Nil by default.
    public init(
        name: String,
        reasons: [ReportForm.Reason],
        reportQuestion: Text,
        detailsRequired: Bool = false,
        blockMessage: Text? = nil,
        report: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void,
        block: (@MainActor () async throws -> Void)? = nil
    ) {
        self.init(
            name: name,
            reasons: reasons,
            reportQuestion: reportQuestion,
            detailsRequired: detailsRequired,
            blockMessage: blockMessage,
            report: report,
            block: block
        ) {
            EmptyView()
        }
    }
}

#Preview("Safety menu") {
    ThemesPreview {
        SafetyMenu(
            name: "Asha",
            reasons: [ReportForm.Reason(id: "fake", title: Text(verbatim: "Fake profile"))],
            reportQuestion: Text(verbatim: "Why are you reporting Asha?"),
            report: { _, _ in },
            block: {},
            more: { Button(String("Hide profile"), systemImage: "eye.slash") {} }
        )
    }
}
