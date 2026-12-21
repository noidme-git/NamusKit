import SwiftUI

/// The progress of something on its way, such as an order, as a Live Activity draws it: on the lock screen, and in the
/// Dynamic Island's expanded, compact and minimal forms.
///
/// The app owns ActivityKit, its attributes and its push updates: it gives each of its activity's layouts this view,
/// in the ``LiveProgressLayout`` it's drawn in, with the steps and the arrival its state holds. The views use nothing
/// an app extension can't, so they draw in the app's widget extension as they do in the app.
///
/// - `lockScreen` and `expanded`: the app's `brand`, such as its mark, and `title`, its words, then the steps in a
///   ``StepProgress`` and the arrival in an ``ArrivalText``. The lock screen keeps the theme's margin around them; the
///   expanded island has its own.
/// - `compactLeading` and `minimal`: the step it's at, in a ``StepMarker``: the first current or failed, else the last
///   done, else the first.
/// - `compactTrailing`: the arrival, on one line.
///
/// ```swift
/// ActivityConfiguration(for: OrderAttributes.self) { context in
///     LiveProgressTemplate(.lockScreen, stages: context.state.steps, arrival: context.state.arrival) {
///         Text("Your order")
///     } brand: {
///         Image("Mark")
///     }
/// } dynamicIsland: { context in
///     DynamicIsland {
///         DynamicIslandExpandedRegion(.bottom) {
///             LiveProgressTemplate(.expanded, stages: context.state.steps, arrival: context.state.arrival) {
///                 Text("Your order")
///             }
///         }
///     } compactLeading: {
///         LiveProgressTemplate(.compactLeading, stages: context.state.steps, arrival: nil) { EmptyView() }
///     } compactTrailing: {
///         LiveProgressTemplate(.compactTrailing, stages: [], arrival: context.state.arrival) { EmptyView() }
///     } minimal: {
///         LiveProgressTemplate(.minimal, stages: context.state.steps, arrival: nil) { EmptyView() }
///     }
/// }
/// ```
///
/// - States: each step upcoming, current, done or failed; the arrival known or not.
///
/// VoiceOver reads each layout's step and arrival in words: on the lock screen and in the expanded island, the title,
/// then the steps as ``StepProgress`` reads them, "Packed, Step 2 of 4, current", then the arrival, "Thursday, 24
/// December"; in the compact and minimal islands, the step's title, its place and its status, as one element, and the
/// arrival as ``ArrivalText`` reads it. Its words take the theme's text roles, which grow with Dynamic Type as far as
/// the system lets a Live Activity's text grow; the steps' titles give way at accessibility sizes as ``StepProgress``'s
/// do. Every part mirrors in right-to-left languages. The template writes nothing to the log of its own: the app writes
/// its updates.
///
/// Don't use it in the app's own screens, where a ``StepProgress`` or a ``ShipmentTimeline`` shows the same steps with
/// room to spare.
///
/// - Made of: the app's brand and title, a ``StepProgress``, a ``StepMarker`` and an ``ArrivalText``.
/// - Used by: an app's Live Activities for deliveries, rides and orders being made.
public struct LiveProgressTemplate<Title: View, Brand: View>: View {
    private let layout: LiveProgressLayout
    private let stages: [ProgressStep]
    private let arrival: ClosedRange<Date>?
    private let title: Title
    private let brand: Brand

    /// Creates the progress in one of a Live Activity's layouts.
    ///
    /// - Parameters:
    ///   - layout: Where it's drawn.
    ///   - stages: The steps, in order, each with its status.
    ///   - arrival: The first and last day it may arrive on; nil while it's unknown, which draws nothing.
    ///   - title: The app's words for what's on its way, such as "Your order".
    ///   - brand: The app's mark; none by default.
    public init(
        _ layout: LiveProgressLayout,
        stages: [ProgressStep],
        arrival: ClosedRange<Date>?,
        @ViewBuilder title: () -> Title,
        @ViewBuilder brand: () -> Brand = { EmptyView() }
    ) {
        self.layout = layout
        self.stages = stages
        self.arrival = arrival
        self.title = title()
        self.brand = brand()
    }

    @Environment(\.resolvedTheme) private var theme

    /// The progress in its layout.
    public var body: some View {
        switch layout {
        case .lockScreen:
            full
                .padding(theme.spacing.medium)
        case .expanded:
            full
        case .compactLeading, .minimal:
            if let stage = LiveProgressTemplateLook.shownStage(of: stages) {
                StepMarker(status: stage.status, number: stage.index + 1)
                    .viewAccessibility(LiveProgressTemplateLook.stageAccessibility(stage, of: stages))
            }
        case .compactTrailing:
            ArrivalText(arrival)
                .textRole(.caption)
                .lineLimit(1)
        }
    }

    /// The brand and the title, the steps and the arrival, from the leading edge.
    private var full: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            HStack(spacing: theme.spacing.small) {
                brand
                title
                    .textRole(.headline)
            }
            StepProgress(stages)
            ArrivalText(arrival)
                .textRole(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A Live Activity's progress rules: what each layout shows and what VoiceOver hears of the step. Pure value code.
enum LiveProgressTemplateLook {
    /// The step a small island shows: its place, from 0, and its status.
    struct Stage: Hashable {
        /// The step's place, from 0.
        let index: Int
        /// Its status.
        let status: ProgressStep.Status
    }

    /// Whether `layout` shows the app's brand: the lock screen and the expanded island, which have room for it.
    static func showsBrand(_ layout: LiveProgressLayout) -> Bool {
        layout == .lockScreen || layout == .expanded
    }

    /// The step the small islands show: the first current or failed, else the last done, as once it has arrived, else
    /// the first, as before it starts; nil without steps.
    static func shownStage(of stages: [ProgressStep]) -> Stage? {
        if let focus = StepProgressLook.focus(of: stages) {
            return Stage(index: focus.index, status: focus.status)
        }
        if let done = stages.indices.last(where: { stages[$0].status == .complete }) {
            return Stage(index: done, status: .complete)
        }
        return stages.first.map { Stage(index: 0, status: $0.status) }
    }

    /// What VoiceOver hears of `stage` among `stages` in the small islands: one element, its title, then its place and
    /// status, "Packed, Step 2 of 4, current".
    static func stageAccessibility(_ stage: Stage, of stages: [ProgressStep]) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(stages[stage.index].title)),
            value: .kit(StepProgressLook.place(stage.index + 1, of: stages.count, status: stage.status))
        )
    }
}

#Preview("Live progress template") {
    ThemesPreview {
        LiveProgressTemplate(
            .lockScreen,
            stages: [
                ProgressStep(id: "placed", title: Text(verbatim: "Placed"), status: .complete),
                ProgressStep(id: "packed", title: Text(verbatim: "Packed"), status: .current),
                ProgressStep(id: "sent", title: Text(verbatim: "Sent"), status: .upcoming)
            ],
            arrival: nil
        ) {
            Text(verbatim: "Your order")
        } brand: {
            Image(systemName: "shippingbox.fill")
        }
        .frame(width: 360)
    }
}
