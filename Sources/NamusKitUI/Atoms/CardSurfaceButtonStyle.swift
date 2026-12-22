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
/// .buttonStyle(.cardSurface)
/// ```
///
/// A card that's one choice among others, such as an address at checkout, is selected with
/// `.buttonStyle(.cardSurface(isSelected:))`: while it is, the card takes the theme's selected look, in the accent's
/// colours and edged where the theme outlines selection, as a selected chip is.
///
/// Pressed, the card dims and settles a little, as the kit's other buttons do (only dims where motion is reduced).
/// Under a pointer, its surface rises a level where the theme shows height, as its elevated family does: a larger
/// shadow in a light appearance and a lighter tone in a dark one. Disabled, its words and symbols take the disabled
/// colour, as the kit's other buttons' do. VoiceOver reads it as one button, by its content. Like the system's
/// buttons, it plays no haptic of its own: mark what its action did with `haptic(_:trigger:)`. It writes nothing to
/// the log: the card's action writes what it does.
///
/// Don't put another button in the card: VoiceOver reads the card as one button, so a second one inside can't be
/// reached. Give the card's other actions a context menu or accessibility actions.
///
/// - Made of: the theme's card surface, raised under a pointer, with the kit's press response.
/// - Used by: ``CategoryTile``, ``CollectionCard``, ``DealCard``, ``ProductCard``, ``ProfileTile``, ``PromotionTile``,
///   ``RailSplit``'s entries, and an app's cards that open something.
public struct CardSurfaceButtonStyle: ButtonStyle {
    private let isSelected: Bool

    /// Creates the style.
    ///
    /// - Parameter isSelected: Whether the card is the one chosen among others; false by default.
    public init(isSelected: Bool = false) {
        self.isSelected = isSelected
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        CardSurfaceButtonChrome(configuration: configuration, isSelected: isSelected)
    }

    /// The surface a card button asks for: the card, which people act on, `isSelected` or not, carrying a label of
    /// `role` that's enabled or not, raised `raise` levels under a pointer.
    nonisolated static func request(
        isSelected: Bool,
        role: ButtonRole?,
        isEnabled: Bool,
        raise: Int
    ) -> SurfaceRequest {
        SurfaceRequest(
            role: .card,
            isSelected: isSelected,
            isInteractive: true,
            content: SurfaceContent(role: role, isEnabled: isEnabled),
            raise: raise
        )
    }
}

extension ButtonStyle where Self == CardSurfaceButtonStyle {
    /// A button that's a whole card, on the theme's card surface.
    public static var cardSurface: CardSurfaceButtonStyle {
        CardSurfaceButtonStyle()
    }

    /// A button that's a whole card, on the theme's card surface, in its selected look while `isSelected`.
    ///
    /// - Parameter isSelected: Whether the card is the one chosen among others.
    public static func cardSurface(isSelected: Bool) -> CardSurfaceButtonStyle {
        CardSurfaceButtonStyle(isSelected: isSelected)
    }
}

/// A card button's surface, press, pointer and disabled looks.
private struct CardSurfaceButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused
    @State private var isHovered = false

    var body: some View {
        let shape = theme.corners.shape(for: .card)
        configuration.label
            .clipShape(shape)
            .contentShape(shape)
            .surface(
                CardSurfaceButtonStyle.request(
                    isSelected: isSelected,
                    role: configuration.role,
                    isEnabled: isEnabled,
                    raise: isHovered ? 1 : 0
                ),
                in: shape
            )
            .focusRing(isFocused: isFocused, in: shape)
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed, settles: !theme.drawsGlass(for: .card))
            .animation(theme.motion.animation(.quick), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

#Preview("Card surface button") {
    ThemesPreview {
        Button {} label: {
            Text(verbatim: "Open")
                .padding()
        }
        .buttonStyle(.cardSurface)
        Button {} label: {
            Text(verbatim: "Sold out")
                .padding()
        }
        .buttonStyle(.cardSurface)
        .disabled(true)
        Button {} label: {
            Text(verbatim: "Chosen")
                .padding()
        }
        .buttonStyle(.cardSurface(isSelected: true))
    }
}
