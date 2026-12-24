import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The shop's banner art, which the home's hero and a landing's top show: drawn as every loaded image is.
@MainActor
struct ShopBannerArtTests {
    /// A landing clipped its art to a corner of its own, so where an app's loaded-image tokens left images unclipped,
    /// the landing's art alone stayed rounded.
    @Test("It's clipped as every loaded image is, by the loaded image's tokens: to the card's corners, or not")
    func corners() async throws {
        let rounded = try await Self.widths(under: LoadedImageTokens())
        let square = try await Self.widths(under: LoadedImageTokens(isClipped: false))
        #expect(rounded.top < rounded.middle, "by default, in the card's rounded corners")
        #expect(square.top == square.middle, "unclipped, square to its corners")
    }

    /// The art, its picture the red probe, drawn 300 points wide under `tokens` once it has loaded: how many pixels of
    /// the probe its first row shows, and how many its middle row does.
    private static func widths(under tokens: LoadedImageTokens) async throws -> (top: Int, middle: Int) {
        let drawn = DrawnAccessibility(
            ShopBannerArt(art: ImageReference(id: "banner"))
                .frame(width: 300)
                .componentTokens(\.loadedImage, tokens)
                .imageLoader(PictureLoader(try ComponentDirection.probeImage(ComponentDirection.red))),
            theme: Theme.Family.solid.theme
        )
        func pixels() -> Pixels? {
            drawn.draw().flatMap(Pixels.init)
        }
        await settle(drawn) { pixels()?.rows(showing: ComponentDirection.red).isEmpty == false }
        let shown = try #require(pixels())
        let rows = shown.rows(showing: ComponentDirection.red)
        let top = try #require(rows.first, "the art drew")
        let bottom = try #require(rows.last)
        func width(_ row: Int) -> Int {
            (0..<shown.width).count { shown.shows(ComponentDirection.red, column: $0, row: row) }
        }
        return (width(top), width((top + bottom) / 2))
    }
}

/// A loader that hands back one picture for every image.
private final class PictureLoader: ImageLoader {
    private let picture: Image

    init(_ picture: Image) {
        self.picture = picture
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        picture
    }
}
