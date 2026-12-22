import NamusKitCore
import SwiftUI

extension View {
    /// Presents the kit's report form in a sheet while `isPresented` is true. The sheet stays open while a report
    /// sends: Close, a swipe and VoiceOver's escape all wait until the app answers.
    ///
    /// ```swift
    /// Button("Report") { isReporting = true }
    ///     .reportSheet(
    ///         isPresented: $isReporting,
    ///         question: Text("Why are you reporting this?"),
    ///         reasons: [
    ///             ReportForm.Reason(id: "spam", title: Text("Spam")),
    ///             ReportForm.Reason(id: "other", title: Text("Something else"), requiresDetails: true),
    ///         ]
    ///     ) { reason, details in
    ///         try await reports.send(reason: reason, details: details)
    ///     }
    /// ```
    ///
    /// The form says how a report went while the sheet shows; a report that fails once the app took the sheet away is
    /// said in an alert, and one the app cancels by throwing `CancellationError` is said nowhere. While a report sends,
    /// Close reads as dimmed and VoiceOver's escape does nothing. The sheet writes under "ui.report-form", as its form
    /// does: at info how it closed, by its close button, VoiceOver's escape or elsewhere, and how far the report got.
    /// Never the reason or the details.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the sheet shows. The sheet sets it to false as it closes.
    ///   - title: The sheet's title, in its navigation bar; none by default.
    ///   - question: The form's question, which names its reasons, such as "Why are you reporting this?".
    ///   - reasons: The reasons the form offers, each saying whether it needs details written as well.
    ///   - report: How the app sends a report: the chosen reason's identifier and the details, trimmed. Throw where it
    ///     fails, and the form says so, or `CancellationError` where the app stopped it itself, which isn't a failure.
    ///
    /// - Made of: a system sheet holding a navigation stack with a ``ReportForm`` and a Close button, on the sheet
    ///   surface, and an alert.
    /// - Used by: ``SafetyMenu``, and an app's report links and buttons for a person, a listing or a message.
    public func reportSheet(
        isPresented: Binding<Bool>,
        title: Text? = nil,
        question: Text,
        reasons: [ReportForm.Reason],
        report: @escaping @MainActor (_ reasonID: String, _ details: String) async throws -> Void
    ) -> some View {
        reportSheet(
            item: Binding(
                get: { isPresented.wrappedValue ? ReportSheetShown() : nil },
                set: { isPresented.wrappedValue = $0 != nil }
            ),
            title: title,
            question: question,
            reasons: reasons
        ) { _, reasonID, details in
            try await report(reasonID, details)
        }
    }

    /// Presents the kit's report form in a sheet for `item` while it isn't nil, such as the review whose Report people
    /// tapped. The app's `report` is given the item.
    ///
    /// ```swift
    /// ReviewRow(review, onReport: { reporting = review })
    ///     .reportSheet(
    ///         item: $reporting,
    ///         title: Text("Report review"),
    ///         question: Text("Why are you reporting this review?"),
    ///         reasons: reviewReasons
    ///     ) { review, reason, details in
    ///         try await reviews.report(review.id, reason: reason, details: details)
    ///     }
    /// ```
    ///
    /// It stays open, says how a report went and writes to the log as
    /// `reportSheet(isPresented:title:question:reasons:report:)` does.
    ///
    /// - Parameters:
    ///   - item: What's being reported; the sheet shows while it isn't nil, and sets it to nil as it closes.
    ///   - title: The sheet's title, in its navigation bar; none by default.
    ///   - question: The form's question, which names its reasons, such as "Why are you reporting this review?".
    ///   - reasons: The reasons the form offers, each saying whether it needs details written as well.
    ///   - report: How the app sends a report: the item, the chosen reason's identifier and the details, trimmed.
    ///     Throw where it fails, and the form says so, or `CancellationError` where the app stopped it itself, which
    ///     isn't a failure.
    ///
    /// - Made of: a system sheet holding a navigation stack with a ``ReportForm`` and a Close button, on the sheet
    ///   surface, and an alert.
    /// - Used by: ``SafetyMenu``, and an app's report links and buttons for a person, a listing or a message.
    public func reportSheet<Item: Identifiable>(
        item: Binding<Item?>,
        title: Text? = nil,
        question: Text,
        reasons: [ReportForm.Reason],
        report: @escaping @MainActor (_ item: Item, _ reasonID: String, _ details: String) async throws -> Void
    ) -> some View {
        modifier(
            ReportSheetPresenter(item: item, title: title, question: question, reasons: reasons, report: report)
        )
    }
}

/// What the Bool form of the report sheet presents: the one sheet it shows, so both forms take one path.
private struct ReportSheetShown: Identifiable {
    let id = 0
}

/// Presents the report form in a sheet for an item, keeps it open while the report sends, and says in an alert a
/// report that failed once the sheet had gone: the one report presenter.
struct ReportSheetPresenter<Item: Identifiable>: ViewModifier {
    @Binding var item: Item?
    let title: Text?
    let question: Text
    let reasons: [ReportForm.Reason]
    let report: @MainActor (Item, String, String) async throws -> Void

    @EnvironmentLog private var log
    /// Where the sheet's report stands, how the person closed it, and whether the alert says it failed.
    @State private var state = ReportSheetState()

    func body(content: Content) -> some View {
        content
            .sheet(item: $item, onDismiss: closed) { shown in
                ReportSheetContent(
                    title: title,
                    question: question,
                    reasons: reasons,
                    canClose: state.canClose,
                    close: { source in
                        state.closing = source
                        item = nil
                    },
                    send: { reasonID, details in
                        try await ReportSheetLook.send(
                            state: $state,
                            isShown: { item != nil },
                            report: { try await report(shown, reasonID, details) }
                        )
                    }
                )
            }
            .alert(Text(KitWords.couldNotDoThat), isPresented: $state.hasFailed) {}
    }

    /// The sheet went: writes how, and how far the report got.
    private func closed() {
        ReportSheetLook.closed(&state, events: ReportFormEvents(log: log))
    }
}

/// The sheet's content: the report form in a navigation stack, with Close, which waits while a report sends, on the
/// sheet surface; a container VoiceOver's escape closes, as a kit sheet is.
struct ReportSheetContent: View {
    let title: Text?
    let question: Text
    let reasons: [ReportForm.Reason]
    /// Whether the person may close the sheet: not while a report sends.
    let canClose: Bool
    /// Closes the sheet, noting how.
    let close: @MainActor (SheetCloseSource) -> Void
    /// Sends the report through the presenter.
    let send: @MainActor (_ reasonID: String, _ details: String) async throws -> Void

    var body: some View {
        NavigationStack {
            titled(ReportForm(question, reasons: reasons, submit: send))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            close(.closeButton)
                        } label: {
                            Text(KitWords.close)
                        }
                        .disabled(!canClose)
                    }
                }
        }
        .viewAccessibility(SheetChromeLook.accessibility) { (source: SheetCloseSource) in
            if canClose {
                close(source)
            }
        }
        .interactiveDismissDisabled(!canClose)
        .sheetSurface()
    }

    /// `form` with the sheet's title in the navigation bar, where it has one.
    @ViewBuilder
    private func titled(_ form: ReportForm) -> some View {
        if let title {
            form.navigationTitle(title)
        } else {
            form
        }
    }
}

/// Where the sheet's report stands, how the person closed the sheet, and whether the presenter's alert says the report
/// failed: one value, so the sheet's Close, its alert and its log agree.
struct ReportSheetState: Hashable {
    /// How far the report in the sheet got.
    enum Report: Hashable, Sendable, CaseIterable {
        /// Nothing went yet, or the last send failed or was cancelled.
        case notSent
        /// The app is sending it.
        case sending
        /// The app has it.
        case sent
    }

    /// How far the report got.
    private(set) var report = Report.notSent
    /// Whether the presenter's alert says the report failed.
    var hasFailed = false
    /// How the person closed the sheet; nil where it closed some other way.
    var closing: SheetCloseSource?

    /// Whether the person may close the sheet: not while the report sends, so its outcome is seen.
    var canClose: Bool {
        report != .sending
    }

    /// The report started sending.
    mutating func startSending() {
        report = .sending
    }

    /// The report's send ended as `ending`, while the sheet `isShown` or not: sent where it went, and not sent
    /// otherwise. A failure once the sheet has gone shows the alert, because the form that would say it no longer
    /// shows; one the app cancelled shows nothing.
    mutating func endSending(_ ending: AwaitedWork.Ending, isShown: Bool) {
        report = ending == .went ? .sent : .notSent
        if ending == .failed && !isShown {
            hasFailed = true
        }
    }

    /// After the sheet went: forgets how it closed and, unless a send is still on its way, the report.
    mutating func sheetClosed() {
        closing = nil
        if report != .sending {
            report = .notSent
        }
    }
}

/// What the report sheet does as a report sends and as the sheet closes.
enum ReportSheetLook {
    /// Sends the report through the app's `report`, with `state` marking it sending while it runs, so the sheet stays
    /// open, then sent, or not sent where it failed or the app cancelled it. A failure is thrown again, so the form
    /// says it while it shows; `isShown` tells whether the sheet still does, where the alert says it instead.
    @MainActor
    static func send(
        state: Binding<ReportSheetState>,
        isShown: @MainActor () -> Bool,
        report: @MainActor () async throws -> Void
    ) async throws {
        state.wrappedValue.startSending()
        do {
            try await report()
            state.wrappedValue.endSending(.went, isShown: isShown())
        } catch {
            let ending: AwaitedWork.Ending = AwaitedWork.wasCancelled(error) ? .cancelled : .failed
            state.wrappedValue.endSending(ending, isShown: isShown())
            throw error
        }
    }

    /// The sheet closed: writes how, and how far the report got, then forgets both, keeping a send on its way.
    static func closed(_ state: inout ReportSheetState, events: ReportFormEvents) {
        events.closed(source: state.closing ?? .elsewhere, report: state.report)
        state.sheetClosed()
    }
}
