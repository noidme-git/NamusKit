import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The ring that parts a round part from what it's drawn over, such as a face in a stack or a presence dot on a face:
/// how wide it is, what it adds to the view's size, what it's drawn in, and that it has one owner.
@MainActor
struct CutOutTests {
    @Test("The ring is the theme's emphasized edge wide, which is at least thin, at any display scale", arguments: [
        2.0, 3.0
    ])
    func width(displayScale: CGFloat) {
        func borders(emphasized: Theme.BorderWidth) -> Theme.Borders {
            Theme.Borders(emphasized: emphasized) { _ in .none }
        }
        #expect(CutOutLook.width(borders(emphasized: .thin), displayScale: displayScale) == 1)
        #expect(CutOutLook.width(borders(emphasized: .thick), displayScale: displayScale) == 2)
        #expect(CutOutLook.width(borders(emphasized: .hairline), displayScale: displayScale) == 1, "never below thin")
        #expect(CutOutLook.width(borders(emphasized: .none), displayScale: displayScale) == 1, "never below thin")
    }

    @Test("A view cut out grows by the ring at every side: 10 by 10 lays out at 14 by 14 in the solid theme")
    func addsTheRing() throws {
        let cut = Color.red.frame(width: 10, height: 10).cutOut(on: .background, in: .circle).theme(.solid)
        let image = try #require(OffscreenDrawing.image(of: cut, scale: 1))
        #expect(image.width == 14)
        #expect(image.height == 14)
    }

    @Test("The ring is drawn in the role's surface around the view, and nothing is drawn past it")
    func drawsTheRole() throws {
        let palette = Theme.solid.palette(for: .light)
        let screen = SurfaceLook(SurfaceRequest(role: .background), in: Theme.solid, appearance: .light)
        try #require(screen.fill == .color(palette.background), "the screen is the palette's background")
        let red = ComponentDirection.red
        let cut = Color(red).frame(width: 10, height: 10).cutOut(on: .background, in: .rectangle)
        let pixels = try ComponentDirection.draw(cut, in: .solid, direction: .leftToRight)
        // Drawn with 8 points of room around it, at two pixels a point: the ring from 8 to 10, the view from 10 to 20.
        #expect(pixels.width == 60)
        #expect(pixels.shows(palette.background, column: 17, row: 30), "the ring, at the leading side")
        #expect(pixels.shows(palette.background, column: 30, row: 41), "the ring, under the view")
        #expect(pixels.shows(red, column: 30, row: 30), "the view, inside the ring")
        #expect(!pixels.isVisible(inside: PixelFrame(left: 0, top: 0, width: 15, height: 60)), "nothing past the ring")
    }

    /// Each avatar part kept a copy of the ring's width and drew the ring itself, so a third part would have copied
    /// it again.
    @Test("Cut-outs have one owner: no part of the kit keeps a ring width of its own")
    func oneOwner() throws {
        let copies = try KitSources.files(withExtension: "swift").filter { file in
            KitSources.code(of: file.text).contains(/func cutOutWidth\b/)
        }
        #expect(copies.map(\.path).isEmpty, "\(copies.map(\.path))")
    }
}
