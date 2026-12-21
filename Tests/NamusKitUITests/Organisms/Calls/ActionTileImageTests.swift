import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An action tile with the app's picture as its face, such as a service's logo, loaded through the app's image loader:
/// the picture in the symbol's shape once it's there, the symbol until then and wherever it fails.
@MainActor
struct ActionTileImageTests {
    static let logo = ImageReference(id: "pay-logo", accessibilityLabel: Text(verbatim: "Pay logo"))

    @Test("The picture shows once it's loaded; loading, failed, hidden or without a loader, the symbol stays")
    func showsOnceLoaded() {
        #expect(ActionTileLook.showsImage(.loaded))
        #expect(!ActionTileLook.showsImage(.loading))
        #expect(!ActionTileLook.showsImage(.failed))
        #expect(!ActionTileLook.showsImage(.concealed))
        #expect(!ActionTileLook.showsImage(.empty))
    }

    @Test(
        "Until its picture loads, a tile with a picture draws as one with its symbol does, in every theme and style",
        arguments: Theme.Family.allCases, ActionTile.Style.allCases
    )
    func symbolUntilLoaded(family: Theme.Family, style: ActionTile.Style) throws {
        let symbol = ActionTile(Text(verbatim: "Pay"), systemImage: "creditcard", style: style) {}
        let picture = ActionTile(Text(verbatim: "Pay"), image: Self.logo, systemImage: "creditcard", style: style) {}
        let drawnSymbol = try ComponentDirection.draw(symbol, in: family, direction: .leftToRight)
        let drawnPicture = try ComponentDirection.draw(picture, in: family, direction: .leftToRight)
        #expect(drawnPicture.width == drawnSymbol.width && drawnPicture.height == drawnSymbol.height)
        #expect(drawnPicture.ink == drawnSymbol.ink, "\(family), \(style)")
    }

    /// `tiles`, their pictures loaded through a loader that hands back a half-clear picture, drawn in `family` side by
    /// side in time: each drawn again until every picture has loaded, as each tells the views around it through
    /// `LoadedImageStageKey`, then a few times more, as each tile follows the stage it heard. Drawn in step, so what
    /// moves in the theme's motion, such as the picture fading in, stands at the same point in each.
    static func loaded<Tile: View>(_ tiles: [Tile], family: Theme.Family) async throws -> [Pixels] {
        let heard = tiles.map { _ in HeldValue<LoadedImageStage?>(nil) }
        let drawn = zip(tiles, heard).map { tile, heard in
            DrawnAccessibility(
                tile
                    .imageLoader(HalfClearPictureLoader())
                    .padding(8)
                    .environment(\.colorScheme, .light)
                    .environment(\._accessibilityReduceTransparency, true)
                    .overlayPreferenceValue(LoadedImageStageKey.self) { reported -> Color in
                        heard.value = reported
                        return Color.clear
                    },
                theme: family.theme
            )
        }
        func redrawAll() async {
            await Task.yield()
            drawn.forEach { $0.redraw() }
        }
        for _ in 0..<20 where heard.contains(where: { $0.value != .loaded }) {
            await redrawAll()
        }
        try #require(heard.allSatisfy { $0.value == .loaded }, "the pictures loaded")
        // Each tile hears the stage after the pass that reported it, and follows it on a later one.
        await redrawAll()
        return try drawn.map { try #require($0.draw().flatMap { Pixels($0) }) }
    }

    /// Once its picture loaded, the tile drew it over the whole symbol with nothing behind it, so a logo with clear
    /// parts showed the symbol through them.
    @Test(
        "Once its picture loads, it shows in the tile's shape and the symbol no longer shows through its clear parts",
        arguments: Theme.Family.allCases, ActionTile.Style.allCases
    )
    func pictureHidesSymbol(family: Theme.Family, style: ActionTile.Style) async throws {
        func tile(_ symbol: String) -> some View {
            ActionTile(Text(verbatim: "Pay"), image: Self.logo, systemImage: symbol, style: style) {}
        }
        let drawn = try await Self.loaded([tile("creditcard"), tile("star.fill")], family: family)
        let (card, star) = (drawn[0], drawn[1])
        #expect(!card.rows(showing: ComponentDirection.red).isEmpty, "\(family), \(style): the picture shows")
        #expect(card.matches(star), "\(family), \(style): the same tile whatever the symbol under the picture")
    }

    @Test("VoiceOver reads it as the symbol's tile, by its word and count; the picture says nothing the word doesn't")
    func reading() {
        let tile = ActionTile(Text(verbatim: "Pay"), image: Self.logo, systemImage: "creditcard", badgeCount: 2) {}
        let applied = AppliedAccessibilityReading.values(in: tile.environment(\.imageLoader, FakeImageLoader(.image)))
        let expected = ActionTileLook.accessibility(isToggle: false, isOn: false, badgeCount: 2, progress: nil)
        #expect(applied.contains(expected))
        #expect(applied.contains(.hidden), "the picture is decoration")
    }

    @Test("Each form takes its word as a key, a resource, a string or a Text, and a tap writes tapped, never the word")
    func formsAndLog() throws {
        let resource = LocalizedStringResource(stringLiteral: "Pay")
        let tiles = [
            ActionTile(resource, image: Self.logo, systemImage: "creditcard") {},
            ActionTile(String("Pay"), image: Self.logo, systemImage: "creditcard") {},
            ActionTile(Text(verbatim: "Pay"), image: nil, systemImage: "creditcard") {}
        ]
        #expect(tiles.count == 3)
        let log = ComponentLog()
        var paid = 0
        try DrawnAccessibility(
            ActionTile(Text(verbatim: "Pay"), image: Self.logo, systemImage: "creditcard") { paid += 1 }.log(log.log)
        ).activate()
        #expect(paid == 1)
        let tile = log.sink.entries.filter { $0.category == ActionTileEvents.category }
        #expect(tile.map(LogCoverageTests.Written.init) == [LogCoverageTests.Written(.info, "tapped")])
    }

    @Test("The gallery shows a tile with the app's picture")
    func sample() {
        #expect(CallSample.allCases.contains(.actionTileImage))
    }
}

/// A loader that hands back one picture, whatever it's asked for: its left half the red probe, its right half clear, as
/// a logo with clear parts is.
private final class HalfClearPictureLoader: ImageLoader {
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil,
            width: 8,
            height: 8,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw FakeLoadFailure.offline }
        context.clear(CGRect(x: 0, y: 0, width: 8, height: 8))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 4, height: 8))
        guard let picture = context.makeImage() else { throw FakeLoadFailure.offline }
        return Image(decorative: picture, scale: 1)
    }
}
