import NamusKitUI
import NamusKitUITesting
import SwiftUI
import Testing

/// A view drawn off screen as the platform draws it on screen, on the Mac and on iOS, which the kit's drawn tests read.
/// On iOS, SwiftUI's `ImageRenderer` drew none of what sits under `glassEffect(_:in:)`, which every surface applies, so
/// every component on a surface came out empty, and it stopped the test process at a part UIKit draws for SwiftUI.
@MainActor
struct OffscreenDrawingTests {
    private static let red = ComponentDirection.red
    private static let blue = ComponentDirection.blue

    @Test("What sits under a surface's glass is drawn, where the glass is the identity, as with Reduce Transparency")
    func drawsUnderGlass() throws {
        let view = Capsule()
            .fill(Color(Self.red))
            .frame(width: 40, height: 20)
            .glassEffect(.identity, in: Capsule())
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap { Pixels($0) })
        #expect(pixels.count(of: Self.red, inColumns: 0..<pixels.width) > 0)
    }

    @Test("A part the system draws for SwiftUI, such as a navigation stack, is drawn with what it holds")
    func drawsSystemParts() throws {
        let view = NavigationStack { Color(Self.blue).frame(width: 40, height: 40) }
            .frame(width: 80, height: 80)
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap { Pixels($0) })
        #expect(pixels.count(of: Self.blue, inColumns: 0..<pixels.width) > 0)
    }

    @Test("Where the view draws nothing the drawing is clear, and its first row is the view's top")
    func clearWhereNothingIsDrawn() throws {
        let view = VStack(spacing: 0) {
            Color(Self.red).frame(width: 10, height: 10)
            Color.clear.frame(width: 10, height: 10)
            Color(Self.blue).frame(width: 10, height: 10)
        }
        .padding(5)
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 1).flatMap { Pixels($0) })
        #expect(pixels.rows(showing: Self.red) == Array(5..<15))
        #expect(pixels.rows(showing: Self.blue) == Array(25..<35))
        #expect(!pixels.isVisible(inside: PixelFrame(left: 5, top: 15, width: 10, height: 10)), "the gap")
        #expect(!pixels.isVisible(outside: PixelFrame(left: 5, top: 5, width: 10, height: 30)), "the padding")
    }

    @Test("At a given scale a view is drawn that many pixels a point, its size first rounded up to whole points")
    func wholePointsAtAScale() throws {
        let image = try #require(OffscreenDrawing.image(of: Color(Self.red).frame(width: 10.5, height: 3), scale: 2))
        #expect(image.width == 22)
        #expect(image.height == 6)
    }

    /// Text on iOS makes a view's ideal height a fraction of a point. Centred in the whole points of its drawing, the
    /// view's edges fell between pixels, and a bar banner's corner came out part drawn.
    @Test("A view is drawn from the drawing's top-leading corner, where text makes its height a fraction of a point")
    func drawnFromTheTopLeadingCorner() throws {
        let view = Text(verbatim: "Aa").font(.body).frame(width: 40).background(Color(Self.red))
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap { Pixels($0) })
        #expect(pixels.colour(column: 0, row: 0).alpha == 255)
    }

    /// A failed check printed each drawing it read with its every byte, a million numbers for a phone's screen: a run
    /// with failures wrote gigabytes of log.
    @Test("A drawing shows itself by its size, as a failed check prints it, never by its every byte")
    func describedBySize() throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(CGContext(
            data: nil,
            width: 30,
            height: 20,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let pixels = try #require(context.makeImage().flatMap { Pixels($0) })
        #expect(String(describing: pixels) == "30 by 20 pixels")
        #expect(Mirror(reflecting: pixels).children.map(\.label) == ["width", "height"])
    }
}
