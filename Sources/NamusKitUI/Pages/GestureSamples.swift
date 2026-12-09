import SwiftUI

/// The samples of the gesture modifiers: a swipe to act, a row that selects, a view that snaps to corners and a hold
/// to act. Each draws at rest, as it shows before people touch it.
enum GestureSample: String, CaseIterable {
    case edgeSwipeAction
    case edgeSwipeActionTrailing
    case selectableRow
    case selectableRowSelecting
    case selectableRowTicked
    case snapsToCorners
    case snapsToCornersTop
    case holdAction
}

/// One of the gesture modifiers' samples, drawn with the theme above it.
struct GestureSampleView: View {
    let sample: GestureSample

    @Environment(\.resolvedTheme) private var theme

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let name = "Ada Lovelace"
    private static let message = "See you at six"
    private static var reply: Text { Text(verbatim: "Reply") }
    private static let rowWidth: CGFloat = 240
    private static let area = CGSize(width: 200, height: 140)

    var body: some View {
        switch sample {
        case .edgeSwipeAction:
            bubble
                .edgeSwipeAction(edge: .leading, systemImage: "arrowshape.turn.up.left", label: Self.reply) {}
        case .edgeSwipeActionTrailing:
            bubble
                .edgeSwipeAction(edge: .trailing, systemImage: "archivebox", label: Text(verbatim: "Archive")) {}
        case .selectableRow:
            row.selectableRow(isSelecting: false, isSelected: .constant(false))
        case .selectableRowSelecting:
            row.selectableRow(isSelecting: true, isSelected: .constant(false))
        case .selectableRowTicked:
            row.selectableRow(isSelecting: true, isSelected: .constant(true))
        case .snapsToCorners:
            floatingArea(corner: .bottomTrailing, allowed: .all)
        case .snapsToCornersTop:
            // Bottom corners aren't allowed, so it rests in the first allowed corner.
            floatingArea(corner: .bottomLeading, allowed: .top)
        case .holdAction:
            Icon(systemImage: "sos", coloring: .danger, textStyle: .title2)
                .padding(theme.spacing.large)
                .overlay {
                    ProgressView(value: 0.3)
                        .progressViewStyle(.ring(tone: .danger))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "Send alert"))
                .holdAction(duration: .seconds(2), progress: .constant(0.3)) {}
        }
    }

    /// A message on a card, as a swipe moves it.
    private var bubble: some View {
        Text(verbatim: Self.message)
            .padding(theme.spacing.medium)
            .surface(.card)
            .accessibilityElement(children: .combine)
    }

    /// A row of a list that can select rows.
    private var row: some View {
        ListRow(Text(verbatim: Self.name), subtitle: Text(verbatim: Self.message)) {
            Avatar(Self.name)
        }
        .frame(width: Self.rowWidth)
    }

    /// A small tile resting in `corner` of an area, as a call shows your own camera.
    private func floatingArea(corner: ScreenCorner, allowed: ScreenCorner.Set) -> some View {
        Color.clear
            .frame(width: Self.area.width, height: Self.area.height)
            .overlay {
                Text(verbatim: "You")
                    .padding(theme.spacing.medium)
                    .surface(.floatingControl)
                    .snapsToCorners(allowed: allowed, corner: .constant(corner))
            }
            .surface(.card)
    }
}
