import SwiftUI

/// The knob people drag along a slider's track.
///
/// It's drawn on the theme's ``SurfaceRole/floatingControl`` surface, in the shape of the theme's square controls: a
/// circle where controls are capsules. Where that surface isn't Liquid Glass, it also takes an edge in the palette's
/// outline colour, at least a point wide, so it stands out at 3:1 on any background. While dragged, it rises a level
/// where the theme shows height and grows a little where it settles as the kit's buttons do; Liquid Glass answers the
/// touch itself. Disabled, as `.disabled(true)` makes it, its glass turns neutral. It grows with Dynamic Type, up to
/// half as large again, and takes touches over at least ``HitArea/minimumSize``.
///
/// ```swift
/// SliderThumb(isDragging: isDragging)
///     .gesture(DragGesture().onChanged { ... }.onEnded { ... })
/// ```
///
/// It's a part of a slider, not a control: the slider places it, handles the drag and is the one element VoiceOver
/// reads and adjusts, so VoiceOver skips the thumb. It writes nothing to the log; the slider writes what people do.
public struct SliderThumb: View {
    private let isDragging: Bool

    /// Creates a thumb.
    ///
    /// - Parameter isDragging: Whether a person is dragging it.
    public init(isDragging: Bool = false) {
        self.isDragging = isDragging
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.displayScale) private var displayScale
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 100

    /// The thumb.
    public var body: some View {
        let side = SliderMetrics.scaled(SliderMetrics.thumbSide, textScale: textScale / 100)
        let shape = theme.corners.squareControl
        let request = SliderThumbLook.request(isDragging: isDragging, isEnabled: isEnabled)
        let edge = SliderThumbLook.edge(drawsGlass: theme.drawsGlass(for: .floatingControl), borders: theme.borders)
        Color.clear
            .frame(width: side, height: side)
            .overlay(shape.strokeBorder(theme.palette.outline, lineWidth: edge.points(displayScale: displayScale)))
            .surface(request, in: shape)
            .scaleEffect(SliderThumbLook.scale(
                isDragging: isDragging,
                drawsGlass: theme.drawsGlass(for: .floatingControl),
                motion: theme.motion
            ))
            .animation(theme.motion.animation(.quick), value: isDragging)
            .minimumHitArea()
            .accessibilityHidden(true)
    }
}

/// What a thumb draws, by its state and the theme.
enum SliderThumbLook {
    /// The surface a thumb asks for: the floating control's, which people act on, a level higher while dragged, and
    /// neutral while disabled.
    static func request(isDragging: Bool, isEnabled: Bool) -> SurfaceRequest {
        SurfaceRequest(
            role: .floatingControl,
            isInteractive: true,
            content: isEnabled ? .standard : .disabled,
            raise: isDragging ? 1 : 0
        )
    }

    /// The thumb's own edge in the palette's outline colour: none where its surface is Liquid Glass, which draws its
    /// own; elsewhere the theme's edge on what people act on, and at least a point.
    static func edge(drawsGlass: Bool, borders: Theme.Borders) -> Theme.BorderWidth {
        drawsGlass ? .none : max(borders.interactive, .thin)
    }

    /// How large the thumb is drawn: grown while dragged where the theme's motion settles controls and the surface
    /// isn't Liquid Glass, which answers the touch itself; else its own size.
    static func scale(isDragging: Bool, drawsGlass: Bool, motion: Theme.MotionStyle) -> CGFloat {
        isDragging && !drawsGlass && motion.settlesPressedControls ? SliderMetrics.draggingScale : 1
    }
}

#Preview("Slider thumb") {
    ThemesPreview {
        SliderThumb()
        SliderThumb(isDragging: true)
        SliderThumb().disabled(true)
    }
}
