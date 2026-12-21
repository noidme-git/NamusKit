import SwiftUI

/// A tile's symbol on its shape, under the app's picture where it has one, with its count and ring, and its word under
/// it.
struct ActionTileFace: View {
    let title: Text
    let systemImage: String
    let image: ImageReference?
    let style: ActionTile.Style
    let isOn: Bool
    let badgeCount: Int
    let progress: Double?
    let backdrop: FloatingButtonStyle.Backdrop
    let fill: Tone?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let tokens = theme.components.actionTile
        let side = ActionTileLook.growth.scaled(tokens.diameter(in: theme), textScale: textScale)
        VStack(spacing: tokens.spacing(in: theme)) {
            ActionTileGlyph(
                systemImage: systemImage,
                style: style,
                fill: ActionTileLook.fillTone(isOn: isOn, onTone: tokens.resolvedOnTone, fill: fill),
                isOn: isOn,
                onTone: tokens.resolvedOnTone,
                backdrop: backdrop,
                side: side
            )
            .overlay {
                if let image {
                    ActionTileImage(image, style: style)
                }
            }
            .overlay {
                if let progress {
                    ProgressView(value: min(max(progress, 0), 1))
                        .progressViewStyle(.ring(tone: tokens.resolvedOnTone))
                        .viewAccessibility(.hidden)
                }
            }
            .overlay(alignment: .topTrailing) {
                if badgeCount > 0 {
                    Badge(count: badgeCount)
                        .viewAccessibility(.hidden)
                }
            }
            title
                .textLook(ActionTileLook.wordLook(over: backdrop))
                .multilineTextAlignment(.center)
                .lineLimit(theme.labelLineLimit)
                // Its marks pass the symbol above it and the tile's other edges.
                .textMarkRoom()
        }
        .opacity(isEnabled ? 1 : theme.opacities.disabled)
    }
}

/// The symbol on its shape: the floating control surface, or the surface over media, while unfilled; an icon tile in
/// the tone while filled; or the symbol alone.
struct ActionTileGlyph: View {
    let systemImage: String
    let style: ActionTile.Style
    /// The tone the shape is filled in, while on or always; nil while it isn't filled.
    let fill: Tone?
    let isOn: Bool
    let onTone: Tone
    let backdrop: FloatingButtonStyle.Backdrop
    let side: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shape = ActionTileLook.shape(style, in: theme)
        switch (style, fill) {
        case (.plain, _):
            Icon(systemImage: systemImage, coloring: .tone(onTone), textStyle: .title2)
                .symbolVariant(isOn ? .fill : .none)
                .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
        case (_, nil):
            Icon(systemImage: systemImage, coloring: ActionTileLook.iconColoring(over: backdrop), textStyle: .title3)
                .frame(width: side, height: side)
                .surface(backdrop.role, in: shape, isInteractive: true)
        case (_, let tone?):
            IconTile(Icon(systemImage: systemImage, textStyle: .title3), fill: tone, side: side, shape: shape)
        }
    }
}
