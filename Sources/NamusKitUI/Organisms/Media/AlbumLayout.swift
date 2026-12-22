import SwiftUI

/// Places its views as an album's tiles, filling the frame it's given: one alone, two side by side, three as one over
/// two, and four two by two, as ``MediaMosaicLook/rows(count:)`` says. The rows share the height and the tiles of a row
/// share its width, with `spacing` between them; past the fourth, a view gets no room.
///
/// Rows of stacks mean the same, but a view that moves to another row, as each one does when the app puts a new one
/// first, becomes another view in another stack, and starts again from nothing: a picture loads again. Here the views
/// are one list, each known by its own identity wherever it's placed, so a view that moves keeps what it holds.
///
/// ```swift
/// AlbumLayout(spacing: spacing) {
///     ForEach(CollectionCardLook.shownCovers(covers)) { cover in
///         LoadedImage(cover.item, failure: .placeholder)
///     }
/// }
/// ```
///
/// It keeps the views' order, which a right-to-left layout mirrors, and writes nothing to the log.
///
/// - Made of: a SwiftUI `Layout`.
/// - Used by: ``CollectionCard``'s covers and ``MediaMosaic``'s tiles.
struct AlbumLayout: Layout {
    /// The space between tiles, across and down.
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = Self.frames(count: subviews.count, in: bounds.size, spacing: spacing)
        for (subview, frame) in zip(subviews, frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// The frames of `count` tiles in an album of `size`, in order, from its top leading corner, `spacing` apart: as
    /// ``MediaMosaicLook/rows(count:)`` places them, the rows sharing the height and each row's tiles its width. Past
    /// the fourth, a tile's frame is empty, at the album's middle.
    static func frames(count: Int, in size: CGSize, spacing: CGFloat) -> [CGRect] {
        let middle = CGRect(x: size.width / 2, y: size.height / 2, width: 0, height: 0)
        var frames = Array(repeating: middle, count: max(count, 0))
        let rows = MediaMosaicLook.rows(count: count)
        let height = share(of: size.height, among: rows.count, spacing: spacing)
        for (rowIndex, row) in rows.enumerated() {
            let width = share(of: size.width, among: row.count, spacing: spacing)
            let top = CGFloat(rowIndex) * (height + spacing)
            for (column, index) in row.enumerated() {
                frames[index] = CGRect(x: CGFloat(column) * (width + spacing), y: top, width: width, height: height)
            }
        }
        return frames
    }

    /// The length of each of `count` equal parts of `length`, with `spacing` between them; none where there are none,
    /// or where the spacing leaves no room.
    static func share(of length: CGFloat, among count: Int, spacing: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        return max((length - spacing * CGFloat(count - 1)) / CGFloat(count), 0)
    }
}
