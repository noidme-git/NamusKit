import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ThumbnailStripTests {
    /// Twelve photos: more than a phone's column shows at once.
    static let photos = (0..<12).map { GalleryItem(id: "photo-\($0)", image: ImageReference(id: "photo-\($0)")) }
    static let clip = GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(42)))

    /// The pictures were drawn at the theme's large control side, 34 points at the regular density, in a scroll view as
    /// tall: taps stopped at its edges, and the areas grown to 44 points overlapped across the gap, so on a phone each
    /// picture took taps over about 34 by 34.
    @Test(
        "A picture is never drawn under the minimum tap area, whatever the family or the token",
        arguments: Theme.Family.allCases
    )
    func side(family: Theme.Family) {
        let theme = ResolvedTheme(theme: family.theme, settings: .standard)
        let standard = ThumbnailStripLook.side(nil, in: theme)
        #expect(standard >= HitArea.minimumSize)
        #expect(standard >= theme.sizes.controlSide(.large))
        #expect(ThumbnailStripLook.side(1, in: theme) == HitArea.minimumSize)
        #expect(ThumbnailStripLook.side(200, in: theme) > HitArea.minimumSize, "a larger token is kept")
    }

    /// With more pictures than fit, the ring of the one showing went off the screen after a swipe of the pages.
    @Test("The picture showing is the one the strip keeps in view; none where none shows or it's out of range")
    func shownID() {
        #expect(ThumbnailStripLook.shownID(11, in: Self.photos) == "photo-11")
        #expect(ThumbnailStripLook.shownID(0, in: Self.photos) == "photo-0")
        #expect(ThumbnailStripLook.shownID(nil, in: Self.photos) == nil)
        #expect(ThumbnailStripLook.shownID(12, in: Self.photos) == nil)
        #expect(ThumbnailStripLook.shownID(-1, in: Self.photos) == nil)
    }

    /// The play mark was sized to the caption text, so at the largest text sizes it covered its picture and spilled
    /// past it into the gap. Drawn on a picture smaller than the mark, which no strip draws, nothing of the mark passes
    /// the picture's edge.
    @Test(
        "A video's play mark is cut at its picture's edge, in every family and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func playMarkStaysOnItsPicture(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ThumbnailStripPicture(item: Self.clip, isSelected: false, retries: 0),
            width: 8,
            height: 8,
            family: family,
            direction: direction
        )
    }

    /// On the Mac text doesn't grow with Dynamic Type, so this holds there either way; it proves the mark's size where
    /// the suite runs on iOS.
    @Test("A video's play mark draws alike at the largest text size and the default one")
    func playMarkKeepsItsSize() throws {
        func ink(at size: DynamicTypeSize) throws -> Int {
            let picture = ThumbnailStripPicture(item: Self.clip, isSelected: false, retries: 0)
                .frame(width: 44, height: 44)
                .environment(\.dynamicTypeSize, size)
                .theme(.solid)
            return try #require(OffscreenDrawing.image(of: picture).flatMap(Pixels.init)).ink
        }
        #expect(try ink(at: .accessibility5) == ink(at: .large))
    }
}
