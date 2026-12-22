import SwiftUI

/// What one family looks like, drawn in that family: its background, with each of `surfaces` on it, top to bottom,
/// each with a little text. A bubble is drawn in the family's own bubble shape, at its side, with room for its tail;
/// any other surface as a card is, across the sample, its text in the headline role.
struct ThemeSample: View {
    let padding: CGFloat
    let surfaces: [SurfaceRole]

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            ForEach(surfaces, id: \.self) { role in
                ThemeSampleSurface(role: role, padding: padding)
            }
        }
        .padding(padding)
        .fixedSize()
        .surface(.background, in: SurfaceShape.roundedRectangle(radius: theme.corners.medium))
    }
}

/// One surface of a family's sample, with a little text: an outgoing bubble at the trailing side and an incoming one
/// at the leading side, each in the family's bubble shape with room for its tail, or any other surface across the
/// sample, as a card is.
private struct ThemeSampleSurface: View {
    let role: SurfaceRole
    let padding: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        switch role {
        case .outgoingBubble:
            let shape = BubbleShape(side: .trailing, run: .alone, in: theme)
            Text(verbatim: ThemePickerLook.sampleText)
                .textRole(.body)
                .padding(.horizontal, padding)
                .padding(.vertical, theme.spacing.xxSmall)
                .padding(.trailing, shape.tailWidth)
                .surface(.outgoingBubble, in: shape)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .incomingBubble:
            let shape = BubbleShape(side: .leading, run: .alone, in: theme)
            Text(verbatim: ThemePickerLook.sampleText)
                .textRole(.body)
                .padding(.horizontal, padding)
                .padding(.vertical, theme.spacing.xxSmall)
                .padding(.leading, shape.tailWidth)
                .surface(.incomingBubble, in: shape)
        case .background, .card, .field, .chip, .bar, .floatingControl, .sheet, .menu, .overlayOnMedia:
            Text(verbatim: ThemePickerLook.sampleText)
                .textRole(.headline)
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .surface(role)
        }
    }
}
