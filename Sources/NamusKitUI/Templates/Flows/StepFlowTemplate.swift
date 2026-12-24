import NamusKitCore
import SwiftUI

/// A task done in steps on one screen: checkout, a return, a sign-up, a report.
///
/// The app passes the current step, how many there are and whether the current step lets people go on, with the
/// step's content for the step it's on; the template lays the step out at the readable width in a scroll view, pins
/// the app's progress above it, and pins the app's bar below it. The bar is given a ``StepFlowProxy`` to move on and
/// back with. Each other part is a slot the app fills or leaves out:
///
/// - `progress`: where the task is, pinned above the step, such as a ``StepProgress``, which tells VoiceOver each new
///   step; without one, announce each new step yourself.
/// - `summary`: what the task comes to, such as an order's lines and total: in a side column on a wide screen, and on a
///   narrow one, or at accessibility text sizes, in a disclosure that starts closed at the top of the step and
///   scrolls with it, labelled by `summaryLabel`, or "Summary" where it draws nothing, as an `if` that's false.
/// - `bar`: the actions, built with the proxy, such as Continue and, on the last step, the app's own Place Order. It
///   draws its own surface, as an ``ActionBar`` does.
///
/// ```swift
/// StepFlowTemplate(step: $checkout.step, count: 3, canContinue: checkout.isStepComplete) {
///     switch checkout.step {
///     case 0: AddressStep(checkout)
///     case 1: PaymentStep(checkout)
///     default: ReviewStep(checkout)
///     }
/// } progress: {
///     StepProgress(checkout.steps)
/// } summary: {
///     ForEach(checkout.lines) { line in FactRow(line) }
/// } summaryLabel: {
///     PriceText(checkout.total)
/// } bar: { flow in
///     if flow.isLast {
///         ActionBar(primary: BarAction("Place Order") { Task { await checkout.placeOrder() } })
///     } else {
///         ActionBar(primary: BarAction("Continue") { flow.next() })
///     }
/// }
/// ```
///
/// From the second step on, the toolbar's back button goes to the step before, in place of the navigation's own,
/// which comes back on the first step to leave the task. A step people can't go on from yet stays put when they try:
/// the template plays the theme's warning haptic and writes that they tried. Give it the step's fields in error, with
/// `focus` and `problems`, and a try shows what to fix at the top of the step, as a ``FormTemplate`` does, and takes
/// people to the first field in error, or with VoiceOver on, VoiceOver to the summary; mark each field with
/// `formField(_:focus:)`. Without them, say on the step why, near what's missing, and announce it, for people who
/// don't see it. The step's content fades in as it changes, in the theme's motion.
///
/// A step with fields to fix, whose last step ends with the app's own action through ``StepFlowProxy/finish(_:)``:
///
/// ```swift
/// StepFlowTemplate(step: $signUp.step, count: 3, focus: $focus, problems: signUp.problems) {
///     SignUpStep(signUp, focus: $focus)
/// } bar: { flow in
///     if flow.isLast {
///         ActionBar(primary: BarAction("Create Account") { flow.finish { signUp.create() } })
///     } else {
///         ActionBar(primary: BarAction("Continue") { flow.next() })
///     }
/// }
/// ```
///
/// VoiceOver reads the template as a container: the progress, what to fix, the summary's disclosure, the step, then
/// the bar; on a wide screen the step's column, then the summary's. The template writes to the log under
/// "ui.step-flow-template": at notice when it appears and goes and each time it moves from one step to another, and at
/// warning when people try to go on from a step that doesn't let them, with how many fields are in error where there
/// are any, each step numbered from 1. It never writes the steps' words or the fields' names.
///
/// - Made of: the template frame, a scroll view of the templates' summary of what to fix and the app's step, a
///   `DisclosureGroup` for the summary on a narrow screen, a toolbar back button, the theme's warning haptic, and the
///   theme's background and bar surfaces and standard motion.
/// - Used by: an app's checkout, returns, sign-up and report flows.
public struct StepFlowTemplate<
    Field: Hashable,
    Content: View,
    Progress: View,
    Summary: View,
    SummaryLabel: View,
    Bar: View
>: View {
    @Binding private var step: Int
    private let count: Int
    private let canContinue: Bool
    /// The keyboard's focus among the step's fields; nil for a flow whose steps have no fields in error.
    private let focus: FocusState<Field?>.Binding?
    private let problems: [FormProblem<Field>]
    private let content: Content
    private let progress: Progress
    private let summary: Summary
    private let summaryLabel: SummaryLabel
    private let bar: (StepFlowProxy) -> Bar

    @State private var blockedAttempts = 0
    @State private var isSummaryExpanded = false
    /// Whether people tried to go on from this step with fields in error, and how often.
    @State private var tries = TemplateProblemTries()
    @AccessibilityFocusState private var isProblemSummaryFocused: Bool

    /// Creates a flow of steps whose step has fields that can be in error.
    ///
    /// - Parameters:
    ///   - step: The step the task is on, from 0.
    ///   - count: How many steps the task has.
    ///   - canContinue: Whether the step lets people go on to the next: true by default.
    ///   - focus: The keyboard's focus among the step's fields, each marked with `formField(_:focus:)`.
    ///   - problems: The current step's fields in error, in the order the summary lists them: a field with two
    ///     problems shows its first. None by default. While there are any, the step doesn't let people go on.
    ///   - content: The content of the step the task is on.
    ///   - progress: Where the task is, pinned above the step. None by default.
    ///   - summary: What the task comes to: a side column on a wide screen, a disclosure at the top of the step
    ///     otherwise. None by default.
    ///   - summaryLabel: The summary's disclosure label on a narrow screen: "Summary" by default, and where it draws
    ///     nothing.
    ///   - bar: The actions, built with the proxy that moves the task on and back, which draw their own surface, as an
    ///     ``ActionBar`` does. None by default.
    public init(
        step: Binding<Int>,
        count: Int,
        canContinue: Bool = true,
        focus: FocusState<Field?>.Binding,
        problems: [FormProblem<Field>] = [],
        @ViewBuilder content: () -> Content,
        @ViewBuilder progress: () -> Progress = { EmptyView() },
        @ViewBuilder summary: () -> Summary = { EmptyView() },
        @ViewBuilder summaryLabel: () -> SummaryLabel = { EmptyView() },
        @ViewBuilder bar: @escaping (StepFlowProxy) -> Bar = { _ in EmptyView() }
    ) {
        self.init(
            step: step,
            count: count,
            canContinue: canContinue,
            fields: (focus, problems),
            content: content(),
            progress: progress(),
            summary: summary(),
            summaryLabel: summaryLabel(),
            bar: bar
        )
    }

    /// The flow, as the public initialisers make it: `fields` is the keyboard's focus and the step's fields in error,
    /// or nil for a flow whose steps have none.
    init(
        step: Binding<Int>,
        count: Int,
        canContinue: Bool,
        fields: (focus: FocusState<Field?>.Binding, problems: [FormProblem<Field>])?,
        content: Content,
        progress: Progress,
        summary: Summary,
        summaryLabel: SummaryLabel,
        bar: @escaping (StepFlowProxy) -> Bar
    ) {
        _step = step
        self.count = count
        self.canContinue = canContinue
        self.focus = fields?.focus
        self.problems = fields?.problems ?? []
        self.content = content
        self.progress = progress
        self.summary = summary
        self.summaryLabel = summaryLabel
        self.bar = bar
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @EnvironmentLog private var log

    /// The flow.
    public var body: some View {
        let proxy = StepFlowProxy(
            step: $step,
            count: count,
            canContinue: canContinue && problems.isEmpty,
            blocked: $blockedAttempts
        )
        ScrollViewReader { reader in
            screen(proxy: proxy, reader: reader)
                .onChange(of: blockedAttempts) {
                    refuse(with: reader)
                }
        }
        .modifier(TemplateStepBack(isShown: step > 0) { proxy.back() })
        .haptic(.warning, trigger: blockedAttempts)
        .focusesProblemSummary(after: tries.refusals, $isProblemSummaryFocused)
        .onChange(of: step) { previous, current in
            StepFlowTemplateEvents(log: log).navigated(from: previous, to: current)
            tries.clear()
        }
    }

    /// The step in its scroll view, with what to fix and the summary's disclosure above it, the side column, the
    /// progress and the bar.
    private func screen(proxy: StepFlowProxy, reader: ScrollViewProxy) -> some View {
        TemplateScreen(StepFlowTemplateEvents.self) { arrangement in
            TemplateColumns(arrangement, sideEdge: .trailing) { column in
                TemplateStepContainer(step: step) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: theme.spacing.large) {
                            if TemplateProblemsLook.shows(
                                tries,
                                fieldCount: TemplateProblemsLook.fieldCount(of: problems)
                            ) {
                                TemplateProblemSummary(
                                    problems: problems,
                                    isFocused: $isProblemSummaryFocused
                                ) { field in
                                    show(field, with: reader)
                                }
                            }
                            if !column.isBesideSideColumn {
                                StepFlowSummaryDisclosure(summary: summary, isExpanded: $isSummaryExpanded) {
                                    TemplateSlot(summaryLabel) { parts in
                                        parts
                                    } otherwise: {
                                        Text(StepFlowTemplateLook.summaryWords)
                                    }
                                }
                            }
                            content
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(column.insets)
                        .padding(.vertical, theme.spacing.large)
                    }
                }
            } side: {
                summary
            }
        } top: { _ in
            progress
        } bottom: {
            bar(proxy)
        }
    }

    /// A try to go on that the step didn't let through: writes it and, with fields in error, shows what to fix and
    /// takes people to the first field in error, or VoiceOver to the summary.
    private func refuse(with reader: ScrollViewProxy) {
        let field = StepFlowTemplateLook.refuse(
            step: step,
            problems: problems,
            tries: &tries,
            isVoiceOverOn: isVoiceOverOn,
            events: StepFlowTemplateEvents(log: log)
        )
        if let field {
            show(field, with: reader)
        }
    }

    /// Gives `field` the keyboard's focus and scrolls it into view, in the theme's motion.
    private func show(_ field: Field, with reader: ScrollViewProxy) {
        guard let focus else { return }
        TemplateProblemsLook.show(field, focus: focus, in: reader, animation: theme.motion.animation(.standard))
    }
}

extension StepFlowTemplate where Field == Never {
    /// Creates a flow of steps whose steps have no fields in error.
    ///
    /// - Parameters:
    ///   - step: The step the task is on, from 0.
    ///   - count: How many steps the task has.
    ///   - canContinue: Whether the step lets people go on to the next: true by default.
    ///   - content: The content of the step the task is on.
    ///   - progress: Where the task is, pinned above the step. None by default.
    ///   - summary: What the task comes to: a side column on a wide screen, a disclosure at the top of the step
    ///     otherwise. None by default.
    ///   - summaryLabel: The summary's disclosure label on a narrow screen: "Summary" by default, and where it draws
    ///     nothing.
    ///   - bar: The actions, built with the proxy that moves the task on and back, which draw their own surface, as an
    ///     ``ActionBar`` does. None by default.
    public init(
        step: Binding<Int>,
        count: Int,
        canContinue: Bool = true,
        @ViewBuilder content: () -> Content,
        @ViewBuilder progress: () -> Progress = { EmptyView() },
        @ViewBuilder summary: () -> Summary = { EmptyView() },
        @ViewBuilder summaryLabel: () -> SummaryLabel = { EmptyView() },
        @ViewBuilder bar: @escaping (StepFlowProxy) -> Bar = { _ in EmptyView() }
    ) {
        self.init(
            step: step,
            count: count,
            canContinue: canContinue,
            fields: nil,
            content: content(),
            progress: progress(),
            summary: summary(),
            summaryLabel: summaryLabel(),
            bar: bar
        )
    }
}

/// The summary where it isn't beside the step: in a disclosure at the top of the step, which scrolls with it, so a
/// long summary, or one at accessibility text sizes, never covers the step. Nothing where the summary is empty.
private struct StepFlowSummaryDisclosure<Summary: View, DisclosureLabel: View>: View {
    let summary: Summary
    @Binding var isExpanded: Bool
    @ViewBuilder let label: DisclosureLabel

    var body: some View {
        TemplateSlot(summary) { parts in
            DisclosureGroup(isExpanded: $isExpanded) {
                parts
            } label: {
                label
            }
        }
    }
}

#Preview("Step flow template") {
    @Previewable @State var step = 0
    ThemesPreview {
        ForEach([390, 1_180], id: \.self) { width in
            StepFlowTemplate(step: $step, count: 3) {
                Text(verbatim: "Step \(step + 1)")
            } progress: {
                Text(verbatim: "Step \(step + 1) of 3")
            } summary: {
                Text(verbatim: "2 items")
            } bar: { flow in
                Button {
                    flow.next()
                } label: {
                    Text(verbatim: flow.isLast ? "Place order" : "Continue")
                }
            }
            .frame(width: CGFloat(width), height: 640)
        }
    }
}
