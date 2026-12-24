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
    /// leading or trailing, so the swipe mirrors in right-to-left languages; give it a symbol that points backward or
    /// forward, such as `arrowshape.turn.up.backward`, rather than left or right, and the symbol turns with it.
    /// Disabled, as `.disabled(true)` makes it, the view doesn't move, and the action isn't offered.
    ///
    /// ```swift
    /// MessageBubble(message)
    ///     .accessibilityElement(children: .combine)
    ///     .edgeSwipeAction(edge: .leading, systemImage: "arrowshape.turn.up.backward", label: "Reply") { source in
    ///         log.info("replied source=\(public: source)")
    ///         reply(to: message)
    ///     }
    /// ```
    ///
    /// VoiceOver, Voice Control and Full Keyboard Access offer the same action under `label`, among the view's
    /// actions, so no one needs the swipe. Name what it does, "Reply", never the gesture: not "Swipe to reply". Apply
    /// it to a view VoiceOver reads as one element. It writes nothing to the log; `action` is told whether the swipe
    /// or the named action asked for it, so log the action and where it came from there.
    ///
    /// Don't use it for actions in a list row that people pick from a menu of several, such as delete and archive:
    /// that's `swipeActions(edge:allowsFullSwipe:content:)`. Give a view one swipe for each edge at most.
    ///
    /// - Made of: a drag, and an ``Icon`` uncovered under the view.
    /// - Used by: ``Bubble``, to reply, ``SearchSuggestionRow``, and an app's own rows, to act with a swipe.
    ///
    /// - Parameters:
    ///   - edge: The edge the symbol is uncovered at, which the view moves away from.
    ///   - systemImage: The SF Symbol uncovered under the view.
    ///   - label: What the action does, which assistive technologies offer it by.
    ///   - threshold: How far, in points, the view moves before letting go acts; nil for the kit's, one and a half
    ///     times the platform's minimum tap area, 66 points on iOS.
    ///   - action: What a swipe past the threshold, or the named action, does, told which of them it was.
    public func edgeSwipeAction(
        edge: HorizontalEdge,
        systemImage: String,
        label: Text,
        threshold: CGFloat? = nil,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        modifier(
            EdgeSwipeActionModifier(
                edge: edge,
                systemImage: systemImage,
                label: label,
                threshold: EdgeSwipeMetrics.resolvedThreshold(threshold),
                action: action
            )
        )
    }

    /// Lets people swipe this view sideways to act, named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - edge: The edge the symbol is uncovered at, which the view moves away from.
    ///   - systemImage: The SF Symbol uncovered under the view.
    ///   - labelKey: What the action does, which assistive technologies offer it by.
    ///   - threshold: How far, in points, the view moves before letting go acts; nil for the kit's.
    ///   - action: What a swipe past the threshold, or the named action, does, told which of them it was.
    public func edgeSwipeAction(
        edge: HorizontalEdge,
        systemImage: String,
        label labelKey: LocalizedStringKey,
        threshold: CGFloat? = nil,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        edgeSwipeAction(
            edge: edge,
            systemImage: systemImage,
            label: Text(labelKey),
            threshold: threshold,
            perform: action
        )
    }

    /// Lets people swipe this view sideways to act, named by a localized string resource, such as one from a
    /// package's own bundle.
    ///
    /// - Parameters:
    ///   - edge: The edge the symbol is uncovered at, which the view moves away from.
    ///   - systemImage: The SF Symbol uncovered under the view.
    ///   - labelResource: What the action does, which assistive technologies offer it by.
    ///   - threshold: How far, in points, the view moves before letting go acts; nil for the kit's.
    ///   - action: What a swipe past the threshold, or the named action, does, told which of them it was.
    @_disfavoredOverload
    public func edgeSwipeAction(
        edge: HorizontalEdge,
        systemImage: String,
        label labelResource: LocalizedStringResource,
        threshold: CGFloat? = nil,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        edgeSwipeAction(
            edge: edge,
            systemImage: systemImage,
            label: Text(labelResource),
            threshold: threshold,
            perform: action
        )
    }

    /// Lets people swipe this view sideways to act, named by a string shown as it is.
    ///
    /// - Parameters:
    ///   - edge: The edge the symbol is uncovered at, which the view moves away from.
    ///   - systemImage: The SF Symbol uncovered under the view.
    ///   - label: What the action does, which assistive technologies offer it by.
    ///   - threshold: How far, in points, the view moves before letting go acts; nil for the kit's.
    ///   - action: What a swipe past the threshold, or the named action, does, told which of them it was.
    @_disfavoredOverload
    public func edgeSwipeAction<Label: StringProtocol>(
        edge: HorizontalEdge,
        systemImage: String,
        label: Label,
        threshold: CGFloat? = nil,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        edgeSwipeAction(
            edge: edge,
            systemImage: systemImage,
            label: Text(label),
            threshold: threshold,
            perform: action
        )
    }

    /// The swipe alone, offered by no name: for a kit view that offers the action by name itself, where VoiceOver
    /// reads it, as a ``Bubble`` whose content keeps its controls apart offers Reply on its time, so the action is
    /// never offered on two parts. `action` is told it was the swipe.
    func edgeSwipeAction(
        edge: HorizontalEdge,
        systemImage: String,
        perform action: @escaping (ActionSource) -> Void
    ) -> some View {
        let swipe = EdgeSwipeActionModifier(
            edge: edge, systemImage: systemImage, label: nil, threshold: EdgeSwipeMetrics.threshold, action: action
        )
        return modifier(swipe)
    }

    /// The swipe as it shows partway through `drag`, for the kit's previews and samples of its dragging and armed
    /// states; it acts on nothing.
    package func edgeSwipeAction(
        edge: HorizontalEdge,
        systemImage: String,
        label: Text,
        showing drag: EdgeSwipeDrag
    ) -> some View {
        modifier(
            EdgeSwipeActionModifier(
                edge: edge,
                systemImage: systemImage,
                label: label,
                threshold: EdgeSwipeMetrics.threshold,
                action: { _ in },
                drag: drag
            )
        )
    }
}

/// The swipe, the symbol under the view, the haptic at the threshold and the named action, where it has a name.
private struct EdgeSwipeActionModifier: ViewModifier {
    let edge: HorizontalEdge
    let systemImage: String
    /// What assistive technologies offer the action by; nil where the view offers it by name itself.
    let label: Text?
    let threshold: CGFloat
    let action: (ActionSource) -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var drag: EdgeSwipeDrag
    @GestureState private var isDragging = false

    /// The swipe, at rest unless `drag` says how far it's got.
    init(
        edge: HorizontalEdge,
        systemImage: String,
        label: Text?,
        threshold: CGFloat,
        action: @escaping (ActionSource) -> Void,
        drag: EdgeSwipeDrag = EdgeSwipeDrag()
    ) {
        self.edge = edge
        self.systemImage = systemImage
        self.label = label
        self.threshold = threshold
        self.action = action
        _drag = State(initialValue: drag)
    }

    func body(content: Content) -> some View {
        let progress = drag.progress(threshold: threshold)
        content
            .offset(x: drag.offset(edge: edge, threshold: threshold))
            .background(alignment: edge == .leading ? .leading : .trailing) {
                Icon(systemImage: systemImage, coloring: drag.isArmed ? .accent : .neutral, textStyle: .body)
                    .imageScale(.large)
                    .scaleEffect(EdgeSwipeLook.symbolScale(progress: progress, motion: theme.motion))
                    .opacity(EdgeSwipeLook.symbolOpacity(progress: progress))
                    .padding(.horizontal, theme.spacing.large)
            }
            .simultaneousGesture(swipe, including: isEnabled ? .all : .subviews)
            .haptic(.impact, trigger: drag.isArmed) { _, isArmed in isArmed }
            .viewAccessibility(EdgeSwipeLook.accessibility(label: label, isEnabled: isEnabled), perform: action)
            .onChange(of: isDragging) { _, isDragging in
                // A drag the system cancelled ends without `onEnded`: the view slides back, and nothing runs.
                guard !isDragging, drag.phase != .idle else { return }
                withAnimation(theme.motion.animation(.standard)) { drag = EdgeSwipeDrag() }
            }
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: HitArea.dragDistance)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                drag = drag.changed(
                    translation: value.translation,
                    edge: edge,
                    layoutDirection: layoutDirection,
                    threshold: threshold
                )
            }
            .onEnded { _ in
                let acts = drag.isArmed
                withAnimation(theme.motion.animation(.standard)) { drag = EdgeSwipeDrag() }
                if acts {
                    action(.gesture)
                }
            }
    }
}

/// The distances a swipe is measured by, from the platform's minimum tap area, so a swipe is as deliberate as a tap
/// is large.
package enum EdgeSwipeMetrics {
    /// How far the view must move before the swipe acts, unless the app gives its own: one and a half times the
    /// minimum tap area, 66 points on iOS.
    package static let threshold = HitArea.minimumSize * 1.5
    /// How much of the finger's movement past the threshold the view follows, so it resists being pulled further.
    static let resistance: CGFloat = 0.25

    /// The threshold a swipe uses: the app's, never less than ``HitArea/dragDistance`` so a swipe still starts before
    /// it acts; or ``threshold`` where the app gives none, or one that isn't a finite number.
    static func resolvedThreshold(_ given: CGFloat?) -> CGFloat {
        guard let given, given.isFinite else { return threshold }
        return max(given, HitArea.dragDistance)
    }
}

/// Where a swipe has got to: which way the drag went, how far along its edge's direction, and whether it's past the
/// threshold. A value the view keeps while the finger is down, and the tests drive.
package struct EdgeSwipeDrag: Equatable {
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

    /// A drag at rest.
    init() {}

    /// A sideways drag `distance` points along the swipe's direction, armed from `threshold` on: how the kit's
    /// previews and samples show a swipe partway through.
    package init(distance: CGFloat, threshold: CGFloat) {
        self.distance = max(distance, 0)
        phase = self.distance >= threshold ? .armed : self.distance > 0 ? .dragging : .idle
    }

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

    /// The action offered under `label` in place of the swipe, while the view is enabled, which tells the action it
    /// came from there; none without a `label`, where the view offers it by name itself. The view keeps its own label,
    /// value, traits and activation.
    static func accessibility(label: Text?, isEnabled: Bool) -> ViewAccessibility {
        guard let label, isEnabled else { return ViewAccessibility() }
        return ViewAccessibility(actions: [.init(.given(label), runs: ActionSource.accessibilityAction)])
    }
}

#Preview("Edge swipe action") {
    ThemesPreview {
        VStack(alignment: .leading) {
            EdgeSwipePreview(distance: 0)
            EdgeSwipePreview(distance: EdgeSwipeMetrics.threshold / 2)
            EdgeSwipePreview(distance: EdgeSwipeMetrics.threshold + 12)
        }
    }
}

/// A row to swipe in a preview: at rest, partway, or past the threshold, `distance` points along.
private struct EdgeSwipePreview: View {
    let distance: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Text(verbatim: "Swipe to the trailing side")
            .padding(theme.spacing.medium)
            .surface(.card)
            .edgeSwipeAction(
                edge: .leading,
                systemImage: "arrowshape.turn.up.backward",
                label: Text(verbatim: "Reply"),
                showing: EdgeSwipeDrag(distance: distance, threshold: EdgeSwipeMetrics.threshold)
            )
    }
}
