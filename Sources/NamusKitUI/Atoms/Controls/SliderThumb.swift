import SwiftUI

/// The knob people drag along a slider's track.
///
/// It's drawn on the theme's ``SurfaceRole/floatingControl`` surface, in the shape of the theme's square controls: a
/// circle where controls are capsules. Where that surface isn't Liquid Glass, the surface gives it an edge in the
/// palette's outline colour, at least a point wide, so it stands out at 3:1 on any background. While dragged, it rises
/// a level where the theme shows height and grows by the scale its slider gives it, where it settles as the kit's
/// buttons do; Liquid Glass answers the touch itself. Disabled, as `.disabled(true)` makes it, its glass turns
/// neutral. Its size follows the control size and the theme's density, 28 points across at the regular ones; it grows
/// with Dynamic Type, up to half as large again, and takes touches over at least ``HitArea/minimumSize``.
///
/// ```swift
/// SliderThumb(isDragging: isDragging)
///     .gesture(DragGesture().onChanged { ... }.onEnded { ... })
/// ```
///
/// It's a part of a slider, not a control, kept inside the kit until an app needs to build its own slider: the slider
/// places it, handles the drag and is the one element VoiceOver reads and adjusts, so VoiceOver skips the thumb. It
/// writes nothing to the log; the slider writes what people do.
package struct SliderThumb: View {
    private let isDragging: Bool
    private let draggingScale: CGFloat

    /// Creates a thumb.
    ///
    /// - Parameters:
    ///   - isDragging: Whether a person is dragging it.
    ///   - draggingScale: How large it grows while dragged, as a scale of its size: the slider's, which keeps it at 1
    ///     or more; ``SliderMetrics/draggingScale`` by default.
    package init(isDragging: Bool = false, draggingScale: CGFloat = SliderMetrics.draggingScale) {
        self.isDragging = isDragging
        self.draggingScale = draggingScale
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @TextScale(relativeTo: .body) private var textScale

    package var body: some View {
        let side = SliderMetrics.growth.scaled(theme.sizes.controlSide(controlSize), textScale: textScale)
        let shape = theme.corners.squareControl
        let request = SliderThumbLook.request(isDragging: isDragging, isEnabled: isEnabled)
        Color.clear
            .frame(width: side, height: side)
            .surface(request, in: shape)
            .scaleEffect(SliderThumbLook.scale(
                isDragging: isDragging,
                draggingScale: draggingScale,
                drawsGlass: theme.drawsGlass(for: .floatingControl),
                motion: theme.motion
            ))
            .animation(theme.motion.animation(.quick), value: isDragging)
            .viewAccessibility(SliderThumbLook.accessibility)
    }
}

/// What a thumb draws, by its state and the theme, and what VoiceOver and touch get from it.
enum SliderThumbLook {
    /// What VoiceOver and touch get from a thumb: VoiceOver skips it, since the slider is the element it reads and
    /// adjusts, and it takes touches over at least ``HitArea/minimumSize``.
    static let accessibility = ViewAccessibility.controlPart

    /// The surface a thumb asks for: the floating control's, which people act on, showing its boundary, a level
    /// higher while dragged, and neutral while disabled.
    static func request(isDragging: Bool, isEnabled: Bool) -> SurfaceRequest {
        SurfaceRequest(
            role: .floatingControl,
            isInteractive: true,
            content: isEnabled ? .standard : .disabled,
            raise: isDragging ? 1 : 0,
            showsBoundary: true
        )
    }

    /// How large the thumb is drawn: grown by `draggingScale` while dragged where the theme's motion settles controls
    /// and the surface isn't Liquid Glass, which answers the touch itself; else its own size.
    static func scale(
        isDragging: Bool,
        draggingScale: CGFloat,
        drawsGlass: Bool,
        motion: Theme.MotionStyle
    ) -> CGFloat {
        isDragging && !drawsGlass && motion.settlesPressedControls ? draggingScale : 1
    }
}

#Preview("Slider thumb") {
    ThemesPreview {
        SliderThumb()
        SliderThumb(isDragging: true)
        SliderThumb().disabled(true)
    }
}
