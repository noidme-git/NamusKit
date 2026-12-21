import SwiftUI

/// A tile's symbol on its shape, or the app's picture in its place once it has loaded, with its count and ring, and its
/// word under it. The face hears where the picture's load is, so the symbol shows until the picture does, and never
/// through a picture's clear parts once it has.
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
    /// Where the app's picture's load is, as the picture reports it.
    @State private var imageStage = LoadedImageStage.loading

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
                side: side,
                showsSymbol: !ActionTileLook.showsImage(image == nil ? .loading : imageStage)
            )
            .overlay {
                if let image {
                    ActionTileImage(image, style: style)
                        .hearsLoadedImage($imageStage)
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
/// the tone while filled; or the symbol alone. Where the app's picture shows in its place, the shape stays and the
/// symbol doesn't (`showsSymbol`).
struct ActionTileGlyph: View {
    let systemImage: String
    let style: ActionTile.Style
    /// The tone the shape is filled in, while on or always; nil while it isn't filled.
    let fill: Tone?
    let isOn: Bool
    let onTone: Tone
    let backdrop: FloatingButtonStyle.Backdrop
    let side: CGFloat
    /// Whether the symbol shows: until the app's picture does.
    var showsSymbol = true

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shape = ActionTileLook.shape(style, in: theme)
        switch (style, fill) {
        case (.plain, _):
            Icon(systemImage: systemImage, coloring: .tone(onTone), textStyle: .title2)
                .symbolVariant(isOn ? .fill : .none)
                .opacity(showsSymbol ? 1 : 0)
                .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
        case (_, nil):
            Icon(systemImage: systemImage, coloring: ActionTileLook.iconColoring(over: backdrop), textStyle: .title3)
                .opacity(showsSymbol ? 1 : 0)
                .frame(width: side, height: side)
                .surface(backdrop.role, in: shape, isInteractive: true)
        case (_, let tone?):
            IconTile(
                Icon(systemImage: systemImage, textStyle: .title3),
                fill: tone,
                side: side,
                shape: shape,
                showsGlyph: showsSymbol
            )
        }
    }
}
