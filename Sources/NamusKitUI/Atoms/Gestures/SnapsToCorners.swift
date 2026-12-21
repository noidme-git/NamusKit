import SwiftUI

extension View {
    /// Floats this small view in a corner of the space it's given, clear of its edges, and lets people drag it to
    /// another: let go, and it settles in the nearest corner it may rest in, such as your own camera during a call.
    ///
    /// Place it over the content it floats above, in a view as large as that content, such as a `ZStack` filling the
    /// screen. It rests the theme's medium spacing in from the edges of the space it's given, so that space must keep
    /// to the safe area: let only the content under it, such as full-screen video, ignore the safe area, and the view
    /// rests clear of the bars and the Home indicator. In a space that ignores the safe area it rests under them, as no
    /// view inside such a space can tell where they are. It moves as far as the finger moves; let go and it settles
    /// where the drag was heading, in the nearest of `allowed`, in the theme's motion, which eases where motion is
    /// reduced. Each change of corner plays the theme's selection haptic. Taps go to the view itself, so a button in it
    /// still works; only a drag moves it. Corners are leading and trailing, so the layout mirrors in right-to-left
    /// languages. A `corner` that isn't allowed rests in the first allowed one.
    ///
    /// ```swift
    /// @State private var corner = ScreenCorner.bottomTrailing
    ///
    /// ZStack {
    ///     CallVideo(call.remote)
    ///         .ignoresSafeArea()
    ///     CallVideo(call.local)
    ///         .frame(width: 96, height: 128)
    ///         .accessibilityElement(children: .combine)
    ///         .accessibilityLabel("Your camera")
    ///         .snapsToCorners(allowed: .all, corner: $corner)
    /// }
    /// ```
    ///
    /// VoiceOver, Voice Control and Full Keyboard Access offer "Move to top left" and the other corners it may move
    /// to, named as the screen shows them, so no one needs the drag; apply it to a view VoiceOver reads as one element.
    /// It writes nothing to the log; the view that owns `corner` writes where it went.
    ///
    /// Don't use it for anything people need to read at length, or for more than one view in the same space, which
    /// would rest on top of each other.
    ///
    /// - Made of: a drag, the area's size, and the theme's spacing, motion and selection haptic.
    /// - Used by: ``ParticipantGrid``, for your own tile; ``CallTemplate``'s own camera and minimized tile; and an
    ///   app's own camera over a call's video, or a call made small.
    ///
    /// - Parameters:
    ///   - allowed: The corners the view may rest in: all four by default.
    ///   - corner: The corner the view rests in, which a drag or a named action changes.
    public func snapsToCorners(allowed: ScreenCorner.Set = .all, corner: Binding<ScreenCorner>) -> some View {
        modifier(SnapsToCornersModifier(allowed: allowed, corner: corner, isFloating: true))
    }

    /// Floats this view in a corner as `snapsToCorners(allowed:corner:)` does while `isFloating`; otherwise it fills
    /// the space it's given, in place, with no drag and no moves to offer, as your own tile does in a call's grid of
    /// several people. Whether it floats changes only values, so the view keeps its identity, and its state, as it
    /// starts and stops floating, and moves between its corner and its place in the theme's motion around it.
    func snapsToCorners(allowed: ScreenCorner.Set, corner: Binding<ScreenCorner>, isFloating: Bool) -> some View {
        modifier(SnapsToCornersModifier(allowed: allowed, corner: corner, isFloating: isFloating))
    }
}

/// The resting place, the drag, the settling, and the named moves, while the view floats; while it doesn't, the same
/// modifiers with values that leave it in place.
private struct SnapsToCornersModifier: ViewModifier {
    let allowed: ScreenCorner.Set
    @Binding var corner: ScreenCorner
    let isFloating: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @Namespace private var space
    @State private var translation = CGSize.zero
    @State private var area = CGSize.zero
    @State private var frame = CGRect.zero
    @GestureState private var isDragging = false

    func body(content: Content) -> some View {
        let resting = CornerSnap.resting(corner, allowed: allowed)
        let accessibility = isFloating
            ? CornerSnap.accessibility(resting: resting, allowed: allowed, layoutDirection: layoutDirection)
            : CornerSnap.inPlaceAccessibility
        let space = space
        content
            .viewAccessibility(accessibility) { (corner: ScreenCorner) in
                withAnimation(theme.motion.animation(.standard)) { self.corner = corner }
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(space))
            } action: { frame in
                self.frame = frame
            }
            .offset(isFloating ? CornerSnap.offset(translation: translation, layoutDirection: layoutDirection) : .zero)
            .gesture(drag, including: isFloating ? .all : .subviews)
            .padding(isFloating ? theme.spacing.medium : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isFloating ? resting.alignment : .center)
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { size in
                area = size
            }
            .coordinateSpace(.named(space))
            .haptic(.selection, trigger: resting)
            .onChange(of: isDragging) { _, isDragging in
                // A drag the system cancelled ends without `onEnded`: the view settles back where it rested.
                guard !isDragging, translation != .zero else { return }
                withAnimation(theme.motion.animation(.standard)) { translation = .zero }
            }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: HitArea.dragDistance)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                translation = value.translation
            }
            .onEnded { value in
                let heading = CGPoint(
                    x: frame.midX + value.predictedEndTranslation.width,
                    y: frame.midY + value.predictedEndTranslation.height
                )
                let layout = CornerSnap.Layout(
                    size: frame.size,
                    area: area,
                    inset: theme.spacing.medium,
                    layoutDirection: layoutDirection
                )
                let next = layout.nearest(to: heading, allowed: allowed)
                withAnimation(theme.motion.animation(.standard)) {
                    corner = next ?? corner
                    translation = .zero
                }
            }
    }
}

/// Where a floating view rests and settles, and what assistive technologies get from it.
///
/// SwiftUI measures frames and drags as the screen shows them, rightward positive, in every layout direction, while
/// `offset(_:)` moves toward the trailing edge, so the drag is turned for the offset, and corners are found on the
/// screen, then named leading or trailing.
enum CornerSnap {
    /// `corner` if it's allowed, else the first allowed corner, else `corner` all the same.
    static func resting(_ corner: ScreenCorner, allowed: ScreenCorner.Set) -> ScreenCorner {
        allowed.contains(ScreenCorner.Set(corner)) ? corner : allowed.corners.first ?? corner
    }

    /// The offset a drag of `translation`, as the screen shows it, gives the view in `layoutDirection`.
    static func offset(translation: CGSize, layoutDirection: LayoutDirection) -> CGSize {
        CGSize(
            width: layoutDirection == .rightToLeft ? -translation.width : translation.width,
            height: translation.height
        )
    }

    /// A floating view in its area, measured as the screen shows them: where it rests in each corner, and which
    /// corner a drag heads for.
    struct Layout: Equatable {
        /// The floating view's size.
        var size: CGSize
        /// The size of the area it floats in.
        var area: CGSize
        /// How far in from each of the area's edges it rests.
        var inset: CGFloat
        /// The layout direction, which says which side is leading.
        var layoutDirection: LayoutDirection

        /// Where the view's centre rests in `corner`.
        func restingCentre(_ corner: ScreenCorner) -> CGPoint {
            CGPoint(
                x: corner.isOnLeft(in: layoutDirection)
                    ? inset + size.width / 2
                    : area.width - inset - size.width / 2,
                y: corner.isTop ? inset + size.height / 2 : area.height - inset - size.height / 2
            )
        }

        /// The allowed corner whose resting place is nearest `point`; nil when none is allowed.
        func nearest(to point: CGPoint, allowed: ScreenCorner.Set) -> ScreenCorner? {
            func distance(_ corner: ScreenCorner) -> CGFloat {
                let centre = restingCentre(corner)
                return hypot(centre.x - point.x, centre.y - point.y)
            }
            return allowed.corners.min { distance($0) < distance($1) }
        }
    }

    /// The moves offered in place of the drag: one to each allowed corner but the one it rests in, named as the
    /// screen shows it; the view keeps its own label, and takes taps over the minimum area.
    static func accessibility(
        resting: ScreenCorner,
        allowed: ScreenCorner.Set,
        layoutDirection: LayoutDirection
    ) -> ViewAccessibility {
        ViewAccessibility(
            actions: allowed.corners.filter { $0 != resting }.map { corner in
                .init(.kit(actionName(corner, layoutDirection: layoutDirection)), runs: corner)
            },
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What a view that could float but rests in place gets: no moves, and the same taps over the minimum area as
    /// while it floats, so its accessibility keeps one structure.
    static let inPlaceAccessibility = ViewAccessibility(minimumHitSide: HitArea.minimumSize)

    /// The name of the move to `corner`, as the screen shows it in `layoutDirection`: "Move to top left" and so on.
    static func actionName(_ corner: ScreenCorner, layoutDirection: LayoutDirection) -> LocalizedStringResource {
        switch (corner.isTop, corner.isOnLeft(in: layoutDirection)) {
        case (true, true):
            LocalizedStringResource(
                "Move to top left",
                bundle: #bundle,
                comment: "An action moving a floating view, such as your camera in a call, to the top left corner."
            )
        case (true, false):
            LocalizedStringResource(
                "Move to top right",
                bundle: #bundle,
                comment: "An action moving a floating view, such as your camera in a call, to the top right corner."
            )
        case (false, true):
            LocalizedStringResource(
                "Move to bottom left",
                bundle: #bundle,
                comment: "An action moving a floating view, such as your camera in a call, to the bottom left corner."
            )
        case (false, false):
            LocalizedStringResource(
                "Move to bottom right",
                bundle: #bundle,
                comment: "An action moving a floating view, such as your camera in a call, to the bottom right corner."
            )
        }
    }
}

#Preview("Snaps to corners") {
    ThemesPreview {
        CornerSnapPreview()
    }
}

/// A small tile resting in a corner of a larger area, in a preview.
private struct CornerSnapPreview: View {
    @State private var corner = ScreenCorner.bottomTrailing
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Color.clear
            .frame(width: 200, height: 140)
            .overlay {
                Text(verbatim: "You")
                    .padding(theme.spacing.medium)
                    .surface(.floatingControl)
                    .snapsToCorners(corner: $corner)
            }
            .surface(.card)
    }
}
