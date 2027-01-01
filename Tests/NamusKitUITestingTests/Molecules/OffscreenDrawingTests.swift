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

    /// A loop that kept every view it drew, thousands for the website's gallery, was stopped by SwiftUI partway, with
    /// no room for the next one.
    @Test("A drawing lets go of its view before it returns, so a loop of drawings holds one view at a time")
    func letsGoOfItsView() {
        weak var kept: Kept?
        func view() -> some View {
            let object = Kept()
            kept = object
            return Keeping(object: object)
        }
        #expect(OffscreenDrawing.image(of: view(), scale: 1) != nil)
        #expect(kept == nil, "drawn")
        #if os(macOS)
        #expect(OffscreenDrawing.settledImage(of: view(), scale: 1) != nil)
        #expect(kept == nil, "drawn once settled in a window")
        #endif
    }

    @Test("In a loop of drawings, each view is gone before the next one is made")
    func holdsOneViewAtATime() {
        weak var kept: Kept?
        func view() -> some View {
            let object = Kept()
            kept = object
            return Keeping(object: object)
        }
        for drawing in 1...3 {
            #expect(kept == nil, "before drawing \(drawing)")
            #expect(OffscreenDrawing.image(of: view(), scale: 1) != nil)
        }
        #expect(kept == nil, "after the last")
    }

    #if os(iOS)
    /// With its layout feedback loop debugging on, as a simulator's settings can leave it, UIKit holds every view it
    /// has laid out until the run loop turns, and a loop of drawings never turns it.
    @Test("On iOS a drawing lets go of its view while UIKit still holds the hosting view it was drawn in")
    func letsGoWhileTheHostIsHeld() {
        weak var kept: Kept?
        let host = HeldValue<UIView?>(nil)
        func view() -> some View {
            let object = Kept()
            kept = object
            return Keeping(object: object).background(HandsOverItsHost(host: host))
        }
        #expect(OffscreenDrawing.image(of: view(), scale: 1) != nil)
        #expect(host.value != nil, "the hosting view is held")
        #expect(kept == nil)
    }
    #endif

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

    /// A bar whose height text made a fraction of a point, drawn over whole points from its top, came out with a
    /// margin under its button a pixel deeper than the one over it. iOS first puts a view's edges on the display's
    /// pixels, a half or a third of a point: 10.5 points take 21 pixels at 2 a point on either.
    @Test("At a given scale a view is drawn that many pixels a point: over whole points on the Mac, pixels on iOS")
    func pixelsAtAScale() throws {
        let image = try #require(OffscreenDrawing.image(of: Color(Self.red).frame(width: 10.5, height: 3), scale: 2))
        #if os(macOS)
        #expect(image.width == 22)
        #else
        #expect(image.width == 21, "10.5 points, to the nearest pixel")
        #endif
        #expect(image.height == 6)
    }

    /// Text on iOS makes ideal widths fractions of a point, and a view laid out at exactly its ideal width can arrange
    /// itself as it does in less, where its parts' widths add up to a hair over it: an action bar put its actions in
    /// a menu and grew taller than the drawing. The Mac gave every view a drawing's whole points to lay out in.
    @Test("At a given scale a view is laid out in its ideal size rounded up to whole points")
    func laidOutInWholePoints() throws {
        // Red where it was given its ideal width rounded up, blue where it got less.
        let view = GeometryReader { proxy in
            Color(proxy.size.width >= 11 ? Self.red : Self.blue)
        }
        .frame(minWidth: 10.5, idealWidth: 10.5, maxWidth: .infinity)
        .frame(height: 3)
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap { Pixels($0) })
        #expect(pixels.count(of: Self.red, inColumns: 0..<pixels.width) > 0)
        #expect(pixels.count(of: Self.blue, inColumns: 0..<pixels.width) == 0)
    }

    /// Text on iOS makes a view's ideal height a fraction of a point. Centred in the whole points of its drawing, the
    /// view's edges fell between pixels, and a bar banner's corner came out part drawn.
    @Test("A view is drawn from the drawing's top-leading corner, where text makes its height a fraction of a point")
    func drawnFromTheTopLeadingCorner() throws {
        let view = Text(verbatim: "Aa").font(.body).frame(width: 40).background(Color(Self.red))
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap { Pixels($0) })
        #expect(pixels.colour(column: 0, row: 0).alpha == 255)
    }

    /// An iPhone's window gives its views the compact size classes, and a template given a tablet's width took its
    /// phone layout there, where on the Mac, whose are regular, the width chose its layout.
    @Test("A view is drawn in the regular size classes, as on the Mac, so the width it's given chooses its layout")
    func drawnInTheRegularSizeClasses() throws {
        let pixels = try #require(OffscreenDrawing.image(of: SizeClassMark(), scale: 1).flatMap { Pixels($0) })
        #expect(pixels.count(of: Self.red, inColumns: 0..<pixels.width) > 0)
        #expect(pixels.count(of: Self.blue, inColumns: 0..<pixels.width) == 0)
    }

    #if os(iOS)
    /// The simulated iPhone lays views out on a third of a point, and a drawing at 2 a point cut those edges through
    /// its pixels: an action bar's margin over its button came out a pixel shallower than the one under it.
    @Test("On iOS a view is laid out on the pixels of the drawing, at its scale")
    func laidOutAtTheDrawingsScale() throws {
        let pixels = try #require(OffscreenDrawing.image(of: DisplayScaleMark(), scale: 2).flatMap { Pixels($0) })
        #expect(pixels.count(of: Self.red, inColumns: 0..<pixels.width) > 0)
        #expect(pixels.count(of: Self.blue, inColumns: 0..<pixels.width) == 0)
    }
    #endif

    /// On iOS every animation was drawn where it ends, and a celebration's sparkle, which bursts and fades as it shows,
    /// was never drawn: the Mac draws a view as it's laid out, before it appears.
    @Test("A view is drawn as it shows: what it plays as it appears is drawn where it starts")
    func drawnAsItShows() throws {
        let pixels = try #require(OffscreenDrawing.image(of: FadesAsItAppears(), scale: 1).flatMap { Pixels($0) })
        #expect(pixels.count(of: Self.red, inColumns: 0..<pixels.width) > 0, "still there as it shows")
    }

    /// Words cut to a few lines add Read More once they've measured themselves, after their first layout: drawn at
    /// the size it had before, an answer card spilled out of its drawing, above and below.
    @Test("A view that changes its size as it's laid out is drawn whole, at the size it settles at")
    func drawnAtItsSettledSize() throws {
        let pixels = try #require(OffscreenDrawing.image(of: GrowsOnceMeasured(), scale: 1).flatMap { Pixels($0) })
        #expect(pixels.height == 20)
        #expect(pixels.rows(showing: Self.red) == Array(0..<10))
        #expect(pixels.rows(showing: Self.blue) == Array(10..<20))
    }

    /// A failed check that a view stayed inside its frame said only that it hadn't: which side its words passed, and
    /// by how much, took a drawing saved and read by hand.
    @Test("A drawing says how many pixels it reaches past each side of a frame")
    func reachPastAFrame() throws {
        let view = Color(Self.red)
            .frame(width: 10, height: 10)
            .padding(.leading, 2)
            .padding(.bottom, 3)
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 1).flatMap { Pixels($0) })
        let frame = PixelFrame(left: 4, top: 0, width: 6, height: 7)
        #expect(pixels.reach(past: frame) == PixelReach(left: 2, top: 0, right: 2, bottom: 3))
        #expect(String(describing: pixels.reach(past: frame)) == "2 past the left, 2 past the right, 3 past the bottom")
        #expect(String(describing: pixels.reach(past: PixelFrame(left: 0, top: 0, width: 12, height: 13))) == "inside")
    }

    /// A script's ink reaches further past its frame as the text grows, and a test held it to the default size's
    /// reach at every size: at the largest, a checkbox's label in Hindi ended 13 pixels past its mark, against 6.
    @Test("Body text's scale at a text size is about as much larger as it's drawn: one at the default size")
    func textScaleAsDrawn() throws {
        func width(_ textSize: DynamicTypeSize) throws -> CGFloat {
            let words = Text(verbatim: "Aa Bb Cc Dd Ee Ff Gg").font(.body).environment(\.dynamicTypeSize, textSize)
            return CGFloat(try #require(OffscreenDrawing.image(of: words, scale: 1)).width)
        }
        #expect(TypeScale.scale(of: .body, at: .large) == 1)
        // A larger size sets its letters a little closer, so the words come out a little less than that much wider.
        let drawn = try width(.accessibility5) / width(.large)
        let scale = TypeScale.scale(of: .body, at: .accessibility5)
        #expect(drawn <= scale && scale <= drawn * 1.1, "drawn \(drawn) times as wide, at \(scale) times the size")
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

/// A red square that adds a blue one under it once it has measured itself, as words cut short add Read More.
private struct GrowsOnceMeasured: View {
    @State private var isMeasured = false

    var body: some View {
        VStack(spacing: 0) {
            Color(ComponentDirection.red)
                .frame(width: 10, height: 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in isMeasured = true }
            if isMeasured {
                Color(ComponentDirection.blue).frame(width: 10, height: 10)
            }
        }
    }
}

/// A red square that fades away over a minute as it appears.
private struct FadesAsItAppears: View {
    @State private var isGone = false

    var body: some View {
        Color(ComponentDirection.red)
            .frame(width: 10, height: 10)
            .opacity(isGone ? 0 : 1)
            .onAppear {
                withAnimation(.linear(duration: 60)) {
                    isGone = true
                }
            }
    }
}

/// Red where it's given the regular size classes, as on the Mac, blue where it's given any other.
private struct SizeClassMark: View {
    @Environment(\.horizontalSizeClass) private var horizontal
    @Environment(\.verticalSizeClass) private var vertical

    var body: some View {
        Color(horizontal == .regular && vertical == .regular ? ComponentDirection.red : ComponentDirection.blue)
            .frame(width: 10, height: 10)
    }
}

#if os(iOS)
/// Red where it's laid out at 2 pixels a point, blue at any other scale.
private struct DisplayScaleMark: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Color(displayScale == 2 ? ComponentDirection.red : ComponentDirection.blue)
            .frame(width: 10, height: 10)
    }
}
#endif
