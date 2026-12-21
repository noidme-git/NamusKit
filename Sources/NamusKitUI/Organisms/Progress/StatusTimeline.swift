import NamusKitCore
import SwiftUI

/// A process's history, top to bottom: a marker for each step on a line that joins them, with its title, its date and,
/// on a tap, its details, such as an order's Placed, Packed, Shipped, Out for delivery and Delivered.
///
/// ```swift
/// StatusTimeline(order.stages.map(\.step))
/// StatusTimeline(application.steps, expanded: $openSteps)
/// StatusTimeline(account.history, expandsDetails: false, collapsedCount: 3)
/// ```
///
/// Each step's marker and the line leading to it show its status by shape as well as colour (``StepMarker``,
/// ``StepConnector``): a ring while it's upcoming, a dot while it's current, a checkmark once it's done, an
/// exclamation mark if it failed. Its date is written in the person's locale and calendar, as a ``TimestampText`` in
/// the tokens' style. A step with a detail is a button that shows the detail under it and hides it again, unless
/// `expandsDetails` is `false`, which shows every detail; the steps shown can be the app's, through `expanded`. With a
/// `collapsedCount`, a long history shows only its newest steps reached, that many, with the steps still to come, under
/// "Show all", which reveals the older ones in the theme's standard motion and stays open. The words take the width the
/// line leaves them and wrap at every text size.
///
/// VoiceOver reads the timeline as a group named "History", and each step in it as one element, in order: its title,
/// its date and, when shown, its detail, then its status, "Done", "Current", "Failed" or "Not started"; a step that
/// shows its detail is a button that says it "Shows the details" or "Hides the details". "Show all" is a button above
/// the steps, which goes once it's used, so VoiceOver moves on to the oldest step it revealed. When the latest step
/// changes while the timeline shows, VoiceOver says "Status updated". Hardware keyboards and Full Keyboard Access reach
/// the buttons, which show the theme's focus ring and take taps over at least ``HitArea/minimumSize``.
///
/// It writes to the log under "ui.status-timeline": at debug, the latest step as it changes, with its status; at info,
/// each detail people show or hide, and a person showing all, with how many steps that revealed at debug. It writes
/// step numbers, counts and statuses, never titles, dates or details.
///
/// Don't use it for the few steps of a task people are working through: that's a ``StepProgress``.
///
/// - Made of: a ``StepMarker`` and a vertical ``StepConnector`` for each step, with its title in a text role and its
///   date as a ``TimestampText``, inside room for script marks; "Show all" in the ``TextButtonStyle``.
/// - Used by: ``ShipmentTimeline``'s stages, and an app's order tracking, application status and account history.
public struct StatusTimeline: View {
    private let steps: [ProgressStep]
    private let expandsDetails: Bool
    private let expanded: Binding<Set<ProgressStep.ID>>?
    private let collapsedCount: Int?

    /// Creates a timeline whose steps show their details on a tap.
    ///
    /// - Parameters:
    ///   - steps: The process's steps, in order, oldest first.
    ///   - expandsDetails: Whether a step's detail shows only once people tap it, the default, or always.
    ///   - collapsedCount: How many of the newest steps reached show until a person asks for all, with the steps
    ///     still to come; nil, the default, for every step.
    public init(_ steps: [ProgressStep], expandsDetails: Bool = true, collapsedCount: Int? = nil) {
        self.steps = steps
        self.expandsDetails = expandsDetails
        expanded = nil
        self.collapsedCount = collapsedCount
    }

    /// Creates a timeline whose steps show their details on a tap, the steps shown kept by the app.
    ///
    /// - Parameters:
    ///   - steps: The process's steps, in order, oldest first.
    ///   - expanded: The identifiers of the steps whose details show.
    ///   - collapsedCount: How many of the newest steps reached show until a person asks for all, with the steps
    ///     still to come; nil, the default, for every step.
    public init(_ steps: [ProgressStep], expanded: Binding<Set<ProgressStep.ID>>, collapsedCount: Int? = nil) {
        self.steps = steps
        expandsDetails = true
        self.expanded = expanded
        self.collapsedCount = collapsedCount
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var ownExpanded: Set<ProgressStep.ID> = []
    @State private var isShowingAll = false
    /// The step VoiceOver is moved to: the oldest one "Show all" revealed, as the button goes.
    @AccessibilityFocusState private var focusedStep: ProgressStep.ID?

    /// The steps whose details show: the app's, or the timeline's own.
    private var expandedSteps: Binding<Set<ProgressStep.ID>> {
        expanded ?? $ownExpanded
    }

    /// The timeline.
    public var body: some View {
        let latest = StatusTimelineLook.latest(of: steps)
        let hidden = StatusTimelineLook.hiddenCount(
            of: steps,
            collapsedCount: collapsedCount,
            isShowingAll: isShowingAll
        )
        VStack(alignment: .leading, spacing: 0) {
            if hidden > 0 {
                Button {
                    StatusTimelineLook.showAll(
                        $isShowingAll,
                        revealing: hidden,
                        motion: theme.motion,
                        events: StatusTimelineEvents(log: log)
                    )
                } label: {
                    Text(KitWords.showAll)
                }
                .buttonStyle(TextButtonStyle())
                .padding(.bottom, theme.components.statusTimeline.spacing(in: theme))
            }
            ForEach(Array(steps.enumerated()).dropFirst(hidden), id: \.element.id) { index, step in
                row(step, at: index)
                    .accessibilityFocused($focusedStep, equals: step.id)
            }
        }
        .textMarkRoom()
        .viewAccessibility(StatusTimelineLook.accessibility)
        .onChange(of: isShowingAll) { _, isShowingAll in
            guard isShowingAll else { return }
            focusedStep = StatusTimelineLook.firstRevealed(steps, collapsedCount: collapsedCount)
        }
        .onChange(of: latest) { _, latest in
            guard let latest else { return }
            StatusTimelineLook.announce(
                latest,
                in: locale,
                announcer: announcer,
                events: StatusTimelineEvents(log: log)
            )
        }
    }

    /// The step at `index`: a button that shows or hides its detail where it has one to hide, else the step alone.
    @ViewBuilder
    private func row(_ step: ProgressStep, at index: Int) -> some View {
        let isExpandable = expandsDetails && step.detail != nil
        let isExpanded = !expandsDetails || expandedSteps.wrappedValue.contains(step.id)
        let next = index + 1 < steps.count ? steps[index + 1].status : nil
        let accessibility = StatusTimelineLook.accessibility(
            of: step,
            isExpandable: isExpandable,
            isExpanded: isExpanded
        )
        if isExpandable {
            Button {
                Self.toggle(step.id, at: index, in: expandedSteps, events: StatusTimelineEvents(log: log))
            } label: {
                TimelineRow(step: step, next: next, showsDetail: isExpanded)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.smallControl))
            .viewAccessibility(accessibility)
        } else {
            TimelineRow(step: step, next: next, showsDetail: isExpanded)
                .viewAccessibility(accessibility)
        }
    }

    /// What a tap on a step does: shows its detail, or hides it if it shows, in `expanded`, and writes which to
    /// `events`. The row moves in the theme's motion as its detail comes and goes.
    static func toggle(
        _ id: ProgressStep.ID,
        at index: Int,
        in expanded: Binding<Set<ProgressStep.ID>>,
        events: StatusTimelineEvents
    ) {
        if expanded.wrappedValue.contains(id) {
            expanded.wrappedValue.remove(id)
            events.collapsed(index + 1)
        } else {
            expanded.wrappedValue.insert(id)
            events.expanded(index + 1)
        }
    }
}

/// One step of a timeline: its marker on the line, and its words beside them, the line running down as far as the
/// words do, to the next step's marker.
private struct TimelineRow: View {
    let step: ProgressStep
    let next: ProgressStep.Status?
    let showsDetail: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let tokens = theme.components.statusTimeline
        HStack(alignment: .top, spacing: theme.spacing.medium) {
            VStack(spacing: 0) {
                StepMarker(status: step.status)
                if let next {
                    StepConnector(leadingTo: next, axis: .vertical)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                step.title
                    .textRole(tokens.resolvedTitleTextRole)
                    .fixedSize(horizontal: false, vertical: true)
                if let date = step.date {
                    TimestampText(date, style: tokens.resolvedDateStyle)
                        .textRole(.secondary)
                }
                if showsDetail, let detail = step.detail {
                    detail
                        .textRole(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, next == nil ? 0 : tokens.spacing(in: theme))
            .multilineTextAlignment(.leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .motion(.standard, value: showsDetail)
    }
}

/// A timeline's rules and what VoiceOver hears of it: pure value code, except
/// ``announce(_:in:announcer:events:)``, which announces through the environment's announcer and writes it.
enum StatusTimelineLook {
    /// The latest step a process has reached: its place, from 0, and its status.
    struct Latest: Hashable {
        /// The step's place, from 0.
        let index: Int
        /// Its status.
        let status: ProgressStep.Status
    }

    /// The latest step reached: the last that isn't upcoming; nil before any is.
    static func latest(of steps: [ProgressStep]) -> Latest? {
        steps.indices.last { steps[$0].status != .upcoming }.map { Latest(index: $0, status: steps[$0].status) }
    }

    /// What VoiceOver hears of the timeline: a group named "History", whose steps keep their own elements, in order.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(
            element: .container,
            label: .words(.kit(LocalizedStringResource(
                "status-timeline.name",
                defaultValue: "History",
                bundle: #bundle,
                comment: "VoiceOver's name for the steps an order or a request went through, such as Placed, Shipped."
            )))
        )
    }

    /// What VoiceOver hears of `step`: one element of its title, date and any detail shown, then its status; a step
    /// that shows or hides its detail is the button's own element, with a hint that says which it does.
    static func accessibility(of step: ProgressStep, isExpandable: Bool, isExpanded: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: isExpandable ? .asDrawn : .combined,
            value: .kit(statusWords(step.status)),
            hint: isExpandable ? .kit(hint(isExpanded: isExpanded)) : nil
        )
    }

    /// "Done", "Current", "Failed" or "Not started": a step's status, in words, keyed by its use, so a "Done" button
    /// or a "Current" location elsewhere never shares its translations.
    static func statusWords(_ status: ProgressStep.Status) -> LocalizedStringResource {
        switch status {
        case .upcoming:
            LocalizedStringResource(
                "step-status.upcoming",
                defaultValue: "Not started",
                bundle: #bundle,
                comment: "VoiceOver's value for a step of an order's or a request's history that hasn't happened yet."
            )
        case .current:
            LocalizedStringResource(
                "step-status.current",
                defaultValue: "Current",
                bundle: #bundle,
                comment: "VoiceOver's value for the step an order or a request is at now, in its history."
            )
        case .complete:
            LocalizedStringResource(
                "step-status.done",
                defaultValue: "Done",
                bundle: #bundle,
                comment: "VoiceOver's value for a step of an order's or a request's history that has happened."
            )
        case .failed:
            LocalizedStringResource(
                "step-status.failed",
                defaultValue: "Failed",
                bundle: #bundle,
                comment: "VoiceOver's value for a step of an order's or a request's history that went wrong."
            )
        }
    }

    /// What activating a step with a detail does: "Shows the details" or "Hides the details".
    static func hint(isExpanded: Bool) -> LocalizedStringResource {
        isExpanded
            ? LocalizedStringResource(
                "Hides the details",
                bundle: #bundle,
                comment: "VoiceOver's hint for a step of an order's history with its details shown: it hides them."
            )
            : LocalizedStringResource(
                "Shows the details",
                bundle: #bundle,
                comment: "VoiceOver's hint for a step of an order's history with details: activating it shows them."
            )
    }

    /// Has VoiceOver say "Status updated", in `locale`, through `announcer`, now the latest step is `latest`, and
    /// writes the change to `events`.
    @MainActor
    static func announce(
        _ latest: Latest,
        in locale: Locale,
        announcer: Announcer,
        events: StatusTimelineEvents
    ) {
        events.latestChanged(to: latest)
        var words = LocalizedStringResource(
            "Status updated",
            bundle: #bundle,
            comment: "What VoiceOver says when an order's or a request's history, on screen, reaches a new step."
        )
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}

/// What a timeline writes to the log, under "ui.status-timeline": the latest step as it changes, with its status, each
/// detail people show or hide, and a person showing all the steps, with how many that revealed. Step numbers, from 1,
/// counts and statuses only, never titles, dates or details.
struct StatusTimelineEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.status-timeline"

    /// Events written to `log`, under the timeline's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The latest step became `latest` while the timeline showed; VoiceOver was told.
    func latestChanged(to latest: StatusTimelineLook.Latest) {
        log.debug("currentChanged step=\(latest.index + 1) status=\(name: latest.status)")
    }

    /// People showed the detail of step `number`, from 1.
    func expanded(_ number: Int) {
        log.info("expanded step=\(number)")
    }

    /// People hid the detail of step `number`, from 1.
    func collapsed(_ number: Int) {
        log.info("collapsed step=\(number)")
    }

    /// A person showed all the steps, revealing `count` older ones hidden until then.
    func showAll(revealing count: Int) {
        log.info("showAll")
        log.debug("revealed count=\(count)")
    }
}

#Preview("Status timeline") {
    let day: TimeInterval = 24 * 60 * 60
    let start = Date(timeIntervalSince1970: 1_796_000_000)
    ThemesPreview {
        StatusTimeline([
            ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: start, status: .complete),
            ProgressStep(
                id: "shipped",
                title: Text(verbatim: "Shipped"),
                detail: Text(verbatim: "Left the warehouse"),
                date: start.addingTimeInterval(day),
                status: .current
            ),
            ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), status: .upcoming)
        ], expandsDetails: false)
        .frame(width: 260)
        StatusTimeline([
            ProgressStep(id: "sent", title: Text(verbatim: "Sent"), date: start, status: .complete),
            ProgressStep(id: "check", title: Text(verbatim: "Checked"), detail: Text(verbatim: "Photo unclear"),
                         status: .failed)
        ])
        .frame(width: 260)
    }
}
