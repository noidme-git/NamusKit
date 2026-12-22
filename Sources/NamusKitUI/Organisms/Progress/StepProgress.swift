import NamusKitCore
import SwiftUI

/// A bar of a task's steps, side by side: a numbered marker for each, joined by lines, with its title under it, such as
/// a checkout's Cart, Address, Payment and Review.
///
/// ```swift
/// StepProgress(checkout.steps)
/// StepProgress(checkout.steps) { stepID in checkout.go(to: stepID) }
/// ```
///
/// Each step's marker and the line leading to it show its status by shape as well as colour (``StepMarker``,
/// ``StepConnector``): a number while it's upcoming or current, a checkmark once it's done, an exclamation mark if it
/// failed. Given `onSelect`, a step that's done is a button that takes people back to it; the others aren't. At
/// accessibility text sizes the titles under the markers give way to the current step's title alone, under the bar,
/// so none is squeezed. The bar runs from the leading edge, the right in right-to-left languages.
///
/// VoiceOver reads the bar as a group named "Steps", and each step in it as one element, in order: its title, then
/// "Step 2 of 4, current", "done", "failed" or "not started"; a step people can go back to is a button. When the step
/// the task is at changes, or fails, while the bar shows, VoiceOver says the new step's place and status. Hardware
/// keyboards and Full Keyboard Access reach the buttons, which show the theme's focus ring and take taps over at least
/// ``HitArea/minimumSize``.
///
/// It writes to the log under "ui.step-progress": at debug, the step the task is at as it changes, and each
/// announcement; at info, each step people go back to. It writes step numbers and statuses, never titles.
///
/// Don't use it for more steps than fit across a phone, about five: show a ``StatusTimeline`` instead. Don't use it
/// for pages people swipe between: that's a ``PageIndicator``.
///
/// - Made of: a ``StepMarker`` and ``StepConnector``s for each step, with its title in a text role, in columns of one
///   width, inside room for script marks.
/// - Used by: ``LiveProgressTemplate``'s lock screen and expanded island, and an app's checkouts, sign-ups and
///   multi-step forms.
public struct StepProgress: View {
    private let steps: [ProgressStep]
    private let onSelect: ((ProgressStep.ID) -> Void)?

    /// Creates a step bar.
    ///
    /// - Parameters:
    ///   - steps: The task's steps, in order.
    ///   - onSelect: What a tap on a step that's done does, given its identifier, such as going back to it; nil, the
    ///     default, for a bar people only read.
    public init(_ steps: [ProgressStep], onSelect: ((ProgressStep.ID) -> Void)? = nil) {
        self.steps = steps
        self.onSelect = onSelect
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The bar.
    public var body: some View {
        let tokens = theme.components.stepProgress
        let focus = StepProgressLook.focus(of: steps)
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            EqualColumnsLayout {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    stepView(step, at: index, tokens: tokens)
                }
            }
            if theme.stacksContent, let focus {
                steps[focus.index].title
                    .textRole(tokens.resolvedTitleTextRole)
                    .fixedSize(horizontal: false, vertical: true)
                    .viewAccessibility(.hidden)
            }
        }
        .textMarkRoom()
        .viewAccessibility(StepProgressLook.accessibility)
        .onChange(of: focus) { _, focus in
            guard let focus else { return }
            StepProgressLook.announce(
                focus,
                count: steps.count,
                in: locale,
                announcer: announcer,
                events: StepProgressEvents(log: log)
            )
        }
    }

    /// The step at `index`: a button where people can go back to it, else its marker and title alone.
    @ViewBuilder
    private func stepView(_ step: ProgressStep, at index: Int, tokens: StepProgressTokens) -> some View {
        let isButton = onSelect != nil && step.status == .complete
        let accessibility = StepProgressLook.accessibility(of: step, at: index, count: steps.count, isButton: isButton)
        if let onSelect, isButton {
            Button {
                Self.select(step, at: index, events: StepProgressEvents(log: log), onSelect: onSelect)
            } label: {
                StepColumn(steps: steps, index: index, tokens: tokens)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.smallControl))
            .viewAccessibility(accessibility)
        } else {
            StepColumn(steps: steps, index: index, tokens: tokens)
                .viewAccessibility(accessibility)
        }
    }

    /// What a tap on a step that's done does: writes that people went back to it, then hands its identifier to
    /// `onSelect`.
    static func select(
        _ step: ProgressStep,
        at index: Int,
        events: StepProgressEvents,
        onSelect: (ProgressStep.ID) -> Void
    ) {
        events.stepTapped(index + 1)
        onSelect(step.id)
    }
}

/// One step's column: half a line in from the step before, its marker, half a line on to the step after, and its
/// title under them, centred, except at accessibility text sizes, where the bar shows the current step's title alone.
private struct StepColumn: View {
    let steps: [ProgressStep]
    let index: Int
    let tokens: StepProgressTokens

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let step = steps[index]
        VStack(spacing: tokens.spacing(in: theme)) {
            HStack(spacing: 0) {
                connector(leadingTo: step.status, isShown: index > 0)
                StepMarker(status: step.status, number: index + 1)
                connector(leadingTo: steps[safe: index + 1]?.status, isShown: index < steps.count - 1)
            }
            if !theme.stacksContent {
                step.title
                    .textRole(tokens.resolvedTitleTextRole)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, theme.spacing.xxSmall)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Half the line to or from a neighbouring step, drawn by the status of the step it leads to; clear where there's
    /// no neighbour, so the first and last markers sit where the others do.
    @ViewBuilder
    private func connector(leadingTo status: ProgressStep.Status?, isShown: Bool) -> some View {
        if isShown, let status {
            StepConnector(leadingTo: status)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
        }
    }
}

extension Array {
    /// The element at `index`, or nil past either end.
    fileprivate subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// A step bar's rules and what VoiceOver hears of it: pure value code, except
/// ``announce(_:count:in:announcer:events:)``, which announces through the environment's announcer and writes it.
enum StepProgressLook {
    /// The step the task is at: its place, from 0, and its status.
    struct Focus: Hashable {
        /// The step's place, from 0.
        let index: Int
        /// Its status: current or failed.
        let status: ProgressStep.Status
    }

    /// The step the task is at: the first that's current or failed; nil when none is, as before it starts or once
    /// it's done.
    static func focus(of steps: [ProgressStep]) -> Focus? {
        steps.indices
            .first { steps[$0].status == .current || steps[$0].status == .failed }
            .map { Focus(index: $0, status: steps[$0].status) }
    }

    /// What VoiceOver hears of the bar: a group named "Steps", whose steps keep their own elements.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(
            element: .container,
            label: .words(.kit(LocalizedStringResource(
                "step-progress.name",
                defaultValue: "Steps",
                bundle: #bundle,
                comment: "VoiceOver's name for the bar that shows the steps of a task, such as a checkout's."
            )))
        )
    }

    /// What VoiceOver hears of `step`, at `index` of `count`: one element, its title, then its place and status, such
    /// as "Step 2 of 4, current"; selected while it's current. A step that's a button is the button's own element,
    /// which it names; any other is an element of its own, its marker and title left out.
    static func accessibility(of step: ProgressStep, at index: Int, count: Int, isButton: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: isButton ? .asDrawn : .ignoringParts,
            label: .words(.given(step.title)),
            value: .kit(place(index + 1, of: count, status: step.status)),
            traits: step.status == .current ? .isSelected : []
        )
    }

    /// "Step 2 of 4, current": a step's place among `count`, from 1, and its status.
    static func place(_ number: Int, of count: Int, status: ProgressStep.Status) -> LocalizedStringResource {
        switch status {
        case .upcoming:
            LocalizedStringResource(
                "Step \(number) of \(count), not started",
                bundle: #bundle,
                comment: """
                    VoiceOver's value for a step of a task, such as a checkout, read after its title: its place among \
                    the steps, then that people haven't reached it. Use %1$lld and %2$lld to change the numbers' \
                    order.
                    """
            )
        case .current:
            LocalizedStringResource(
                "Step \(number) of \(count), current",
                bundle: #bundle,
                comment: """
                    VoiceOver's value for a step of a task, such as a checkout, read after its title: its place among \
                    the steps, then that people are on it now. Use %1$lld and %2$lld to change the numbers' order.
                    """
            )
        case .complete:
            LocalizedStringResource(
                "Step \(number) of \(count), done",
                bundle: #bundle,
                comment: """
                    VoiceOver's value for a step of a task, such as a checkout, read after its title: its place among \
                    the steps, then that people have finished it. Use %1$lld and %2$lld to change the numbers' order.
                    """
            )
        case .failed:
            LocalizedStringResource(
                "Step \(number) of \(count), failed",
                bundle: #bundle,
                comment: """
                    VoiceOver's value for a step of a task, such as a checkout, read after its title: its place among \
                    the steps, then that it went wrong, such as a payment. Use %1$lld and %2$lld to change the \
                    numbers' order.
                    """
            )
        }
    }

    /// Has VoiceOver say the place and status of the step the task is now at, `focus` among `count` steps, in
    /// `locale`, through `announcer`, and writes the change to `events`.
    @MainActor
    static func announce(
        _ focus: Focus,
        count: Int,
        in locale: Locale,
        announcer: Announcer,
        events: StepProgressEvents
    ) {
        events.focusChanged(to: focus)
        var words = place(focus.index + 1, of: count, status: focus.status)
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}

/// What a step bar writes to the log, under "ui.step-progress": the step the task is at as it changes, with its
/// status, and each step people go back to. Step numbers, from 1, and statuses only, never titles.
struct StepProgressEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.step-progress"

    /// Events written to `log`, under the step bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The task moved to the step `focus`, or that step failed, while the bar showed; an announcement was posted.
    func focusChanged(to focus: StepProgressLook.Focus) {
        log.debug("currentChanged step=\(focus.index + 1) status=\(name: focus.status)")
    }

    /// People tapped step `number`, from 1, to go back to it.
    func stepTapped(_ number: Int) {
        log.info("stepTapped step=\(number)")
    }
}

#Preview("Step progress") {
    let steps = [
        ProgressStep(id: "cart", title: Text(verbatim: "Cart"), status: .complete),
        ProgressStep(id: "address", title: Text(verbatim: "Address"), status: .current),
        ProgressStep(id: "payment", title: Text(verbatim: "Payment"), status: .upcoming),
        ProgressStep(id: "review", title: Text(verbatim: "Review"), status: .upcoming)
    ]
    ThemesPreview {
        StepProgress(steps) { _ in }
            .frame(width: 320)
        StepProgress([
            ProgressStep(id: "cart", title: Text(verbatim: "Cart"), status: .complete),
            ProgressStep(id: "payment", title: Text(verbatim: "Payment"), status: .failed),
            ProgressStep(id: "review", title: Text(verbatim: "Review"), status: .upcoming)
        ])
        .frame(width: 320)
    }
}
