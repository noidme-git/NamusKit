import SwiftUI

/// A button that's a whole card, such as a product or a profile in a grid: the label drawn on the theme's card
/// surface, and the card taking taps anywhere on it.
///
/// The style draws the card, so give it the card's content, padded as the card needs, and not a surface of its own.
/// The content is clipped to the card's shape, so a picture can run to its edges. Its edge is a control's, where the
/// theme draws one on what people act on.
///
/// ```swift
/// Button { open(product) } label: {
///     VStack(alignment: .leading, spacing: theme.spacing.small) {
///         productImage
///         Text(product.title).padding(.horizontal, theme.spacing.medium)
///     }
///     .padding(.bottom, theme.spacing.medium)
/// }
/// .buttonStyle(.card)
/// ```
///
/// Pressed, the card dims and settles a little, as the kit's other buttons do (only dims where motion is reduced).
/// Under a pointer, it rises a level where the theme shows height, as its elevated family does. Disabled, it fades.
/// VoiceOver reads it as one button, by its content. Like the system's buttons, it plays no haptic of its own: mark
/// what its action did with `haptic(_:trigger:)`. It writes nothing to the log: the card's action writes what it does.
public struct CardButtonStyle: ButtonStyle {
    /// Creates the style.
    public init() {}

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        CardButtonChrome(configuration: configuration)
    }
}

extension ButtonStyle where Self == CardButtonStyle {
    /// A button that's a whole card, on the theme's card surface.
    public static var card: CardButtonStyle {
        CardButtonStyle()
    }
}

/// A card button's surface, press, pointer and disabled looks.
private struct CardButtonChrome: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        let shape = theme.corners.shape(for: .card)
        let lift = CardButtonLook.hoverShadow(
            isHovered: isHovered,
            material: theme.material(for: .card),
            elevation: theme.elevation
        )
        configuration.label
            .clipShape(shape)
            .contentShape(shape)
            .surface(
                SurfaceRequest(
                    role: .card,
                    isInteractive: true,
                    content: SurfaceContent(role: configuration.role, isEnabled: isEnabled)
                ),
                in: shape
            )
            .shadow(color: lift?.color ?? .clear, radius: lift?.radius ?? 0, y: lift?.yOffset ?? 0)
            .opacity(isEnabled ? 1 : CardButtonLook.disabledOpacity)
            .pressResponse(isPressed: configuration.isPressed, settles: !theme.drawsGlass(for: .card))
            .animation(theme.motion.animation(.quick), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// How a card button shows its state.
enum CardButtonLook {
    /// How far a disabled card fades.
    static let disabledOpacity = 0.5

    /// The shadow a card casts under a pointer, on top of its surface's own: the shadow of one level above its
    /// surface's, where the theme shows height and draws the card solid; nil otherwise, and while no pointer is over
    /// it.
    static func hoverShadow(
        isHovered: Bool,
        material: Theme.SurfaceMaterial,
        elevation: Theme.Elevation
    ) -> SurfaceShadow? {
        guard isHovered, case .solid(let level) = material else { return nil }
        return elevation.shadow(level: Theme.Elevation.clamped(level) + 1)
    }
}

#Preview("Card button") {
    ThemesPreview {
        Button {} label: {
            Text(verbatim: "Open")
                .padding()
        }
        .buttonStyle(.card)
        Button {} label: {
            Text(verbatim: "Sold out")
                .padding()
        }
        .buttonStyle(.card)
        .disabled(true)
    }
}
