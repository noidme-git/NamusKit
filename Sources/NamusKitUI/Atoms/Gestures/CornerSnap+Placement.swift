import SwiftUI

/// Where a floating view rests, and how it's laid there: the corner snap's rests, the spots they name, and the layout
/// that places the view at one.
extension CornerSnap {
    /// Where a floating view may rest, and the app's binding that keeps it: in the nearest of some corners, or
    /// wherever it's dropped.
    @MainActor
    enum Rest {
        /// In one of `allowed`, kept in the binding.
        case corner(Binding<ScreenCorner>, allowed: ScreenCorner.Set)
        /// Wherever it's dropped, kept in the binding as a share of the room.
        case free(Binding<UnitPoint>)

        /// Where the view rests now: its corner's spot, or its own spot kept inside the room.
        var spot: UnitPoint {
            switch self {
            case .corner(let corner, let allowed): CornerSnap.resting(corner.wrappedValue, allowed: allowed).spot
            case .free(let position): CornerSnap.keptInside(position.wrappedValue)
            }
        }

        /// The corner the view rests in; nil while it rests between them.
        var corner: ScreenCorner? {
            CornerSnap.corner(at: spot)
        }

        /// The corners a named move may take it to.
        var allowed: ScreenCorner.Set {
            switch self {
            case .corner(_, let allowed): allowed
            case .free: .all
            }
        }

        /// Moves the view to `corner`, as a named move does.
        func move(to corner: ScreenCorner) {
            switch self {
            case .corner(let binding, _): binding.wrappedValue = corner
            case .free(let position): position.wrappedValue = corner.spot
            }
        }

        /// Settles the view after a drag of `translation`, let go heading `heading` further, both as the screen shows
        /// them: in the nearest allowed corner to where it was heading, or where it was let go. Both count from where
        /// it rests in `layout`, never from a frame measured during the drag, which has moved with the finger already.
        func settle(in layout: Layout, translation: CGSize, heading: CGSize) {
            let start = layout.restingCentre(at: spot)
            switch self {
            case .corner(let corner, let allowed):
                let headed = CGPoint(x: start.x + heading.width, y: start.y + heading.height)
                corner.wrappedValue = layout.nearest(to: headed, allowed: allowed) ?? corner.wrappedValue
            case .free(let position):
                let dropped = CGPoint(x: start.x + translation.width, y: start.y + translation.height)
                position.wrappedValue = layout.spot(droppedAt: dropped)
            }
        }
    }

    /// `spot`, kept inside the room: each share from 0 to 1.
    static func keptInside(_ spot: UnitPoint) -> UnitPoint {
        UnitPoint(x: min(max(spot.x, 0), 1), y: min(max(spot.y, 0), 1))
    }

    /// The corner whose spot is `spot`; nil for a spot between corners.
    static func corner(at spot: UnitPoint) -> ScreenCorner? {
        ScreenCorner.allCases.first { $0.spot == spot }
    }

    /// Lays its view at a spot of the space it fills: the spot's share of the room the view leaves, from the leading
    /// and the top edges, as an alignment lays a view in a corner or the centre. It fills the space it's offered, or
    /// its view's size where that's larger, and offers its view the whole of it. SwiftUI mirrors it in right-to-left
    /// languages, as it does alignments.
    struct Placement: SwiftUI.Layout {
        /// Where the view sits.
        var spot: UnitPoint

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let fitting = subviews.first?.sizeThatFits(proposal) ?? .zero
            return CGSize(
                width: max(proposal.width ?? 0, fitting.width),
                height: max(proposal.height ?? 0, fitting.height)
            )
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let offered = ProposedViewSize(bounds.size)
            for subview in subviews {
                let size = subview.sizeThatFits(offered)
                let origin = CGPoint(
                    x: bounds.minX + spot.x * (bounds.width - size.width),
                    y: bounds.minY + spot.y * (bounds.height - size.height)
                )
                subview.place(at: origin, anchor: .topLeading, proposal: offered)
            }
        }
    }
}
