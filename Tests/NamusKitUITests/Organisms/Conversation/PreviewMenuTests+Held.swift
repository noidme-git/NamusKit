import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The held view and the item in it: a message, its bubble, Try Again where sending failed and its reactions, in a
/// row as wide as the conversation, is what the menu places, lines up with and lifts, and the rest of the row moves
/// with it.
extension PreviewMenuTests {
    /// A row of a conversation, 400 wide, and a bubble in its right half.
    static let row = PreviewMenuLook.Held(
        view: CGRect(x: 0, y: 300, width: 400, height: 80),
        item: CGRect(x: 200, y: 300, width: 180, height: 60)
    )

    @Test("The part a view marks is its item, in the view's space; with none marked, the item is the whole view")
    func heldItem() {
        let view = CGRect(x: 0, y: 300, width: 400, height: 80)
        #expect(PreviewMenuLook.held(view: view, item: CGRect(x: 200, y: 0, width: 180, height: 60)) == Self.row)
        #expect(PreviewMenuLook.held(view: view, item: nil) == .init(view: view, item: view))
    }

    @Test("The view's copy moves as its item is placed, and grows and shrinks around the item's centre")
    func copyFollowsItsItem() {
        let raised = CGRect(x: 200, y: 200, width: 180, height: 60)
        #expect(
            PreviewMenuLook.copyCentre(Self.row, itemAt: raised, in: Self.room) == CGPoint(x: 200, y: 181),
            "the row moved up 100 with its bubble, its centre at (200, 240) on the screen"
        )
        #expect(PreviewMenuLook.copyCentre(Self.row, itemAt: Self.row.item, in: Self.room) == CGPoint(x: 200, y: 281))
        #expect(PreviewMenuLook.scaleAnchor(Self.row) == UnitPoint(x: 0.725, y: 0.375))
        let alone = PreviewMenuLook.Held(view: Self.bubble, item: Self.bubble)
        #expect(PreviewMenuLook.scaleAnchor(alone) == .center)
        #expect(PreviewMenuLook.scaleAnchor(.init(view: .zero, item: .zero)) == .center)
    }

    /// The item's frame is read in the held view's own space and set on the screen by the view's frame there, which
    /// holds only while that space isn't mirrored: a right-to-left screen must find the item where it's drawn.
    @Test(
        "The item a view marks is read where it's drawn on the screen, in either layout direction",
        arguments: LayoutDirection.allCases
    )
    func itemWhereDrawn(direction: LayoutDirection) throws {
        let found = HeldValue<PreviewMenuLook.Held?>(nil)
        let drawnAt = HeldValue<CGRect?>(nil)
        let row = HStack(spacing: 0) {
            Color.clear
                .frame(width: 100, height: 40)
            Color.gray
                .frame(width: 60, height: 40)
                .previewMenuItem()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { drawnAt.value = $0 }
            Color.clear
                .frame(width: 230, height: 40)
        }
        .readsPreviewMenuHeld { found.value = $0 }
        .padding(.leading, 10)
        .environment(\.layoutDirection, direction)
        _ = ImageRenderer(content: row).cgImage
        let held = try #require(found.value)
        #expect(held.item == drawnAt.value)
        #expect(held.view.width == 390)
    }

    /// The menu took the frame of the whole view it was put on, and a bubble fills its row's width: the person's own
    /// message, on the right, had its reactions and actions lined up with the screen's left edge. Then the item was the
    /// bubble alone, so the actions, placed under it, covered the reactions under the bubble in the lifted copy.
    @Test(
        "A bubble's menu is placed by its message, not its row, and lines up with the message's edge",
        arguments: [HorizontalEdge.leading, .trailing], [false, true]
    )
    func heldBubble(side: HorizontalEdge, hasReactions: Bool) throws {
        let found = HeldValue<PreviewMenuLook.Held?>(nil)
        let reactions = hasReactions ? [ReactionSummary(.emoji("👍"), count: 1)] : []
        let bubble = Bubble(side: side, date: BubbleTests.moment, reactions: reactions) {
            Text(verbatim: "See you at 5")
        }
        .readsPreviewMenuHeld { found.value = $0 }
        .frame(width: 390)
        .theme(.solid)
        _ = ImageRenderer(content: bubble).cgImage
        let held = try #require(found.value)
        #expect(held.view.width == 390, "the row, as wide as the conversation")
        #expect(held.item.width < held.view.width, "the bubble, as wide as its words")
        #expect(held.item.maxY == held.view.maxY, "the reactions inside the item, so the actions go under them")
        let screen = CGRect(x: 0, y: 0, width: 390, height: 844)
        let placement = PreviewMenuLook.placement(item: held.item, in: screen, above: 0, below: 0)
        #expect(placement.edge == side)
        let actions = PreviewMenuLook.partMinX(width: 200, placement: placement, in: screen)
        if side == .trailing {
            #expect(actions + 200 == held.view.maxX, "the actions' right edge on the bubble's, at the row's own")
        } else {
            #expect(actions == held.view.minX, "the actions' left edge on the bubble's, at the row's own")
        }
    }
}
