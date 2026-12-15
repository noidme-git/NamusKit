import NamusKitCore
import SwiftUI

/// A task done in steps on one screen: checkout, a return, a sign-up, a report.
///
/// The app passes the current step, how many there are and whether the current step lets people go on, with the
/// step's content for the step it's on; the template lays the step out at the readable width in a scroll view, pins
/// the app's progress above it, and pins the app's bar below it. The bar is given a ``StepFlowProxy`` to move on and
/// back with. Each other part is a slot the app fills or leaves out:
///
/// - `progress`: where the task is, pinned above the step, such as a ``StepProgress``.
/// - `summary`: what the task comes to, such as an order's lines and total: in a side column on a wide screen, and on a
///   narrow one, or at accessibility text sizes, in a pinned disclosure that starts closed, labelled by
///   `summaryLabel`, or "Summary" without one.
/// - `bar`: the actions, built with the proxy, such as Continue and, on the last step, the app's own Place Order.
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
/// which comes back on the first step to leave the task. A step people can't go on from yet stays put when they try,
/// and the template writes that they tried: say on the step why, near what's missing. The step's content fades in
/// as it changes, in the theme's motion.
///
/// VoiceOver reads the template as a container: the progress, the summary's disclosure, the step, then the bar; on a
/// wide screen the step's column, then the summary's. The template writes to the log under "ui.step-flow-template":
/// at notice when it appears and goes and each time it moves from one step to another, and at warning when people try
/// to go on from a step that doesn't let them, each step numbered from 1. It never writes the steps' words.
///
/// - Made of: the template frame, a scroll view of the app's step, a `DisclosureGroup` for the summary on a narrow
///   screen, a toolbar back button, and the theme's background and bar surfaces and standard motion.
/// - Used by: an app's checkout, returns, sign-up and report flows.
public struct StepFlowTemplate<Content: View, Progress: View, Summary: View, SummaryLabel: View, Bar: View>: View {
    @Binding private var step: Int
    private let count: Int
    private let canContinue: Bool
    private let content: Content
    private let progress: Progress
    private let summary: Summary
    private let summaryLabel: SummaryLabel
    private let bar: (StepFlowProxy) -> Bar

    @State private var blockedAttempts = 0
    @State private var isSummaryExpanded = false

    /// Creates a flow of steps.
    ///
    /// - Parameters:
    ///   - step: The step the task is on, from 0.
    ///   - count: How many steps the task has.
    ///   - canContinue: Whether the step lets people go on to the next: true by default.
    ///   - content: The content of the step the task is on.
    ///   - progress: Where the task is, pinned above the step. None by default.
    ///   - summary: What the task comes to: a side column on a wide screen, a pinned disclosure otherwise. None by
    ///     default.
    ///   - summaryLabel: The summary's disclosure label on a narrow screen: "Summary" by default.
    ///   - bar: The actions, built with the proxy that moves the task on and back. None by default.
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
        _step = step
        self.count = count
        self.canContinue = canContinue
        self.content = content()
        self.progress = progress()
        self.summary = summary()
        self.summaryLabel = summaryLabel()
        self.bar = bar
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The flow.
    public var body: some View {
        let proxy = StepFlowProxy(step: $step, count: count, canContinue: canContinue, blocked: $blockedAttempts)
        TemplateFrame(
            StepFlowTemplateEvents.self,
            phase: .loaded,
            refresh: nil,
            hasSideColumn: Summary.self != EmptyView.self
        ) { arrangement in
            TemplateColumns(arrangement, sideEdge: .trailing) {
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, arrangement.readableInset(in: arrangement.mainColumnWidth))
                        .padding(.vertical, theme.spacing.large)
                }
                .id(step)
                .motionTransition(.opacity)
            } side: {
                ScrollView {
                    summary
                        .padding(.vertical, theme.spacing.large)
                }
            }
            .motion(.standard, value: step)
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { arrangement in
            StepFlowTopBar(
                progress: progress,
                showsSummary: Summary.self != EmptyView.self && !arrangement.showsSideColumn,
                isSummaryExpanded: $isSummaryExpanded
            ) {
                summary
            } label: {
                if SummaryLabel.self != EmptyView.self {
                    summaryLabel
                } else {
                    Text(StepFlowTemplateLook.summaryWords)
                }
            }
        } bottom: {
            bar(proxy)
        }
        .navigationBarBackButtonHidden(step > 0)
        .toolbar {
            if step > 0 {
                ToolbarItem(placement: .navigation) {
                    Button {
                        proxy.back()
                    } label: {
                        Label(StepFlowTemplateLook.backWords, systemImage: "chevron.backward")
                    }
                }
            }
        }
        .onChange(of: step) { previous, current in
            StepFlowTemplateEvents(log: log).navigated(from: previous, to: current)
        }
        .onChange(of: blockedAttempts) {
            StepFlowTemplateEvents(log: log).stepBlocked(step)
        }
    }
}

/// The flow's pinned top bar: the app's progress, and on a narrow screen the summary in a disclosure.
private struct StepFlowTopBar<Progress: View, Summary: View, SummaryLabel: View>: View {
    let progress: Progress
    let showsSummary: Bool
    @Binding var isSummaryExpanded: Bool
    @ViewBuilder let summary: Summary
    @ViewBuilder let label: SummaryLabel

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            progress
            if showsSummary {
                DisclosureGroup(isExpanded: $isSummaryExpanded) {
                    summary
                } label: {
                    label
                }
            }
        }
    }
}

/// What a step flow's bar acts with: the step the task is on, whether it may go on, and moving on and back.
///
/// The template gives the bar one as it draws it. Going on from a step that doesn't let people go on stays on it,
/// and the template writes that they tried.
@MainActor
public struct StepFlowProxy {
    private let current: Binding<Int>
    private let blocked: Binding<Int>

    /// How many steps the task has.
    public let count: Int

    /// Whether the step lets people go on to the next.
    public let canContinue: Bool

    /// A proxy moving `step` through `count` steps, where the step lets people go on as `canContinue` says, counting
    /// in `blocked` each try to go on that it doesn't let through.
    init(step: Binding<Int>, count: Int, canContinue: Bool, blocked: Binding<Int>) {
        current = step
        self.count = count
        self.canContinue = canContinue
        self.blocked = blocked
    }

    /// The step the task is on, from 0.
    public var step: Int {
        current.wrappedValue
    }

    /// Whether the task is on its first step.
    public var isFirst: Bool {
        step <= 0
    }

    /// Whether the task is on its last step, where the bar shows the app's own last action.
    public var isLast: Bool {
        step >= count - 1
    }

    /// Goes on to the next step, where the step lets people go on; where it doesn't, stays and records that people
    /// tried. On the last step, does nothing: the task's end is the app's action.
    public func next() {
        guard canContinue else {
            blocked.wrappedValue += 1
            return
        }
        guard !isLast else { return }
        current.wrappedValue = max(step, 0) + 1
    }

    /// Goes back to the step before; on the first step, does nothing.
    public func back() {
        guard !isFirst else { return }
        current.wrappedValue = min(step, count) - 1
    }
}

/// A step flow's words.
enum StepFlowTemplateLook {
    /// "Back": the toolbar button that goes to the step before.
    static var backWords: LocalizedStringResource {
        LocalizedStringResource(
            "step-flow-template.back",
            defaultValue: "Back",
            bundle: #bundle,
            comment: """
                The button at the top of a task done in steps, such as checkout, that goes back to the step before.
                """
        )
    }

    /// "Summary": the label of the summary's disclosure where the app gives none.
    static var summaryWords: LocalizedStringResource {
        LocalizedStringResource(
            "step-flow-template.summary",
            defaultValue: "Summary",
            bundle: #bundle,
            comment: """
                The label of a section people open to see what a task done in steps comes to, such as an order's \
                lines and total during checkout.
                """
        )
    }
}

/// What a step flow template writes to the log, under "ui.step-flow-template": the entries every template writes, each
/// move from one step to another, and each try to go on from a step that doesn't let people, steps numbered from 1.
struct StepFlowTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.step-flow-template"

    let log: Log

    /// Events written to `log`, under the step flow template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The task moved from step `previous` to step `current`, both from 0.
    func navigated(from previous: Int, to current: Int) {
        log.notice("navigated from=\(max(previous, 0) + 1) to=\(max(current, 0) + 1)")
    }

    /// People tried to go on from `step`, from 0, which doesn't let them yet.
    func stepBlocked(_ step: Int) {
        log.warning("stepBlocked step=\(max(step, 0) + 1)")
    }
}
