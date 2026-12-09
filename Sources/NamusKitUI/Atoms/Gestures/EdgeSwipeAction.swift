import SwiftUI

extension View {
    /// Lets people swipe this view sideways, away from `edge`, past a threshold to act, such as replying to a message:
    /// the view follows the finger, uncovering `systemImage`, drawn as an ``Icon``, at `edge`, and acts when it's let
    /// go past the threshold.
    ///
    /// The drag starts only when the finger moves more sideways than up or down, so a list or a scroll view around the
    /// view keeps every vertical scroll; a drag the other way does nothing. Past the threshold the symbol turns from
    /// the palette's colour for marks to the accent and grows to its full size, and the theme's impact haptic plays;
    /// let go there and `action` runs, or let go before it and nothing does. Either way the view slides back in the
    /// theme's motion; where motion is reduced it eases back and the symbol only fades, without growing. `edge` is
    /// leading or trailing, so the swipe mirrors in right-to-left languages. Disabled, as `.disabled(true)` makes it,
    /// the view doesn't move, and the action isn't offered.
    ///
    /// ```swift
    /// MessageBubble(message)
    ///     .accessibilityElement(children: .combine)
    ///     .edgeSwipeAction(edge: .leading, systemImage: "arrowshape.turn.up.left", label: Text("Reply")) {
    ///         reply(to: message)
    ///     }
    /// ```
    ///
    /// VoiceOver, Voice Control and Full Keyboard Access offer the same action under `label`, among the view's
    /// actions, so no one needs the swipe. Name what it does, "Reply", never the gesture: not "Swipe to reply". Apply
    /// it to a view VoiceOver reads as one element. It writes nothing to the log; log the action, and where it came
    /// from, in `action`.
    ///
    /// Don't use it for actions in a list row that people pick from a menu of several, such as delete and archive:
    /// that's `swipeActions(edge:allowsFullSwipe:content:)`. Give a view one swipe for each edge at most.
    ///
    /// - Parameters:
    ///   - edge: The edge the symbol is uncovered at, which the view moves away from.
    ///   - systemImage: The SF Symbol uncovered under the view.
    ///   - label: What the action does, which assistive technologies offer it by.
    ///   - action: What a swipe past the threshold, or the named action, does.
    public func edgeSwipeAction(
        edge: HorizontalEdge,
        systemImage: String,
        label: Text,
        perform action: @escaping () -> Void
    ) -> some View {
        modifier(EdgeSwipeActionModifier(edge: edge, systemImage: systemImage, label: label, action: action))
    }
}

/// The swipe, the symbol under the view, the haptic at the threshold and the named action.
private struct EdgeSwipeActionModifier: ViewModifier {
    let edge: HorizontalEdge
    let systemImage: String
    let label: Text
    let action: () -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var drag = EdgeSwipeDrag()
    @GestureState private var isDragging = false

    func body(content: Content) -> some View {
        let progress = drag.progress(threshold: EdgeSwipeMetrics.threshold)
        content
            .offset(x: drag.offset(edge: edge))
            .background(alignment: edge == .leading ? .leading : .trailing) {
                Icon(systemImage: systemImage, coloring: drag.isArmed ? .accent : .neutral, textStyle: .body)
                    .imageScale(.large)
                    .scaleEffect(EdgeSwipeLook.symbolScale(progress: progress, motion: theme.motion))
                    .opacity(EdgeSwipeLook.symbolOpacity(progress: progress))
                    .padding(.horizontal, theme.spacing.large)
                    .accessibilityHidden(true)
            }
            .simultaneousGesture(swipe, including: isEnabled ? .all : .subviews)
            .haptic(.impact, trigger: drag.isArmed) { _, isArmed in isArmed }
            .accessibleElement(EdgeSwipeLook.element(label: label, isEnabled: isEnabled)) { _ in action() }
            .onChange(of: isDragging) { _, isDragging in
                // A drag the system cancelled ends without `onEnded`: the view slides back, and nothing runs.
                guard !isDragging, drag.phase != .idle else { return }
                withAnimation(theme.motion.animation(.standard)) { drag = EdgeSwipeDrag() }
            }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: EdgeSwipeMetrics.minimumDistance)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                drag = drag.changed(
                    translation: value.translation,
                    edge: edge,
                    layoutDirection: layoutDirection,
                    threshold: EdgeSwipeMetrics.threshold
                )
            }
            .onEnded { _ in
                let acts = drag.isArmed
                withAnimation(theme.motion.animation(.standard)) { drag = EdgeSwipeDrag() }
                if acts {
                    action()
                }
            }
    }
}

/// The distances a swipe is measured by, from the platform's minimum tap area, so a swipe is as deliberate as a tap
/// is large.
enum EdgeSwipeMetrics {
    /// How far the view must move before the swipe acts: one and a half times the minimum tap area, 66 points on iOS.
    static let threshold = HitArea.minimumSize * 1.5
    /// How far a finger moves before the drag counts as one: a quarter of the minimum tap area, so taps stay taps.
    static let minimumDistance = HitArea.minimumSize / 4
    /// How much of the finger's movement past the threshold the view follows, so it resists being pulled further.
    static let resistance: CGFloat = 0.25
}

/// Where a swipe has got to: which way the drag went, how far along its edge's direction, and whether it's past the
/// threshold. A value the view keeps while the finger is down, and the tests drive.
struct EdgeSwipeDrag: Equatable {
    /// What the drag is doing.
    enum Phase: Equatable {
        /// No drag, or one that hasn't moved yet.
        case idle
        /// A sideways drag, before the threshold.
        case dragging
        /// A sideways drag past the threshold: letting go acts.
        case armed
        /// A drag that went up or down first: the scroll view's, which the swipe leaves alone until it ends.
        case ignored
    }

    /// What the drag is doing.
    private(set) var phase = Phase.idle
    /// How far the finger has moved along the swipe's direction, in points, never less than 0.
    private(set) var distance: CGFloat = 0

    /// Whether letting go now acts.
    var isArmed: Bool {
        phase == .armed
    }

    /// The drag after the finger has moved `translation` since it went down, for a swipe away from `edge` in
    /// `layoutDirection`.
    ///
    /// SwiftUI reports a drag's translation as the screen sees it, rightward positive in every layout direction, so
    /// it's turned to run from the leading edge first; a drag that moves more up or down than sideways at its start
    /// is left to the scroll view.
    func changed(
        translation: CGSize,
        edge: HorizontalEdge,
        layoutDirection: LayoutDirection,
        threshold: CGFloat
    ) -> EdgeSwipeDrag {
        var next = self
        if phase == .idle {
            guard abs(translation.width) > abs(translation.height) else {
                next.phase = .ignored
                return next
            }
        }
        guard phase != .ignored else { return next }
        let towardTrailing = layoutDirection == .rightToLeft ? -translation.width : translation.width
        next.distance = max(0, edge == .leading ? towardTrailing : -towardTrailing)
        next.phase = next.distance >= threshold ? .armed : .dragging
        return next
    }

    /// How far the view moves toward the trailing edge, in points, as `offset(x:)` takes it: as far as the finger
    /// moved, up to the threshold, and a quarter of anything past it.
    func offset(edge: HorizontalEdge, threshold: CGFloat = EdgeSwipeMetrics.threshold) -> CGFloat {
        let followed = min(distance, threshold) + max(distance - threshold, 0) * EdgeSwipeMetrics.resistance
        return edge == .leading ? followed : -followed
    }

    /// How far toward the threshold the drag has got, from 0 to 1.
    func progress(threshold: CGFloat) -> Double {
        guard threshold > 0 else { return 0 }
        return min(Double(distance / threshold), 1)
    }
}

/// What a swipe draws under the view, and what assistive technologies get from it.
enum EdgeSwipeLook {
    /// The smallest the symbol is drawn, as it starts to show.
    static let minimumSymbolScale: CGFloat = 0.6

    /// The symbol's opacity: as far as the drag has got toward the threshold, so it shows as it's uncovered.
    static func symbolOpacity(progress: Double) -> Double {
        min(max(progress, 0), 1)
    }

    /// The symbol's scale: growing from ``minimumSymbolScale`` to full size at the threshold, or full size throughout
    /// where motion is reduced, so it only fades.
    static func symbolScale(progress: Double, motion: Theme.MotionStyle) -> CGFloat {
        guard motion != .reduced else { return 1 }
        return minimumSymbolScale + (1 - minimumSymbolScale) * CGFloat(min(max(progress, 0), 1))
    }

    /// The action offered under `label` in place of the swipe, while the view is enabled. The view keeps its own
    /// label, value and traits.
    static func element(label: Text, isEnabled: Bool) -> AccessibleElement<SingleAction> {
        AccessibleElement(actions: isEnabled ? [.init(name: label, action: .perform)] : [])
    }
}

#Preview("Edge swipe action") {
    ThemesPreview {
        EdgeSwipePreview()
    }
}

/// A row to swipe in a preview.
private struct EdgeSwipePreview: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Text(verbatim: "Swipe to the trailing side")
            .padding(theme.spacing.medium)
            .surface(.card)
            .edgeSwipeAction(edge: .leading, systemImage: "arrowshape.turn.up.left", label: Text(verbatim: "Reply")) {}
    }
}
