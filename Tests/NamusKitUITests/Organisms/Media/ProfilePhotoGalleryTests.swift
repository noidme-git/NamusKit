import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ProfilePhotoGalleryTests {
    static let photos: [ProfileSummary.Photo] = [
        .visible(id: "first", image: ImageReference(id: "first")),
        .visible(id: "second", image: ImageReference(id: "second")),
        .concealed(id: "third", preview: ImageReference(id: "blurred"))
    ]
    private typealias Look = ProfilePhotoGalleryLook
    private typealias Written = LogCoverageTests.Written

    @Test("A tap on a photo's leading half goes back a photo and on its trailing half on, never past either end")
    func halves() {
        #expect(Look.step(from: 1, side: .leading, count: 3) == 0)
        #expect(Look.step(from: 1, side: .trailing, count: 3) == 2)
        #expect(Look.step(from: 0, side: .leading, count: 3) == 0, "the first stays")
        #expect(Look.step(from: 2, side: .trailing, count: 3) == 2, "the last stays")
        #expect(Look.step(from: 9, side: .leading, count: 3) == 1, "from the nearest end")
    }

    @Test("A tap on a half is written at info with its side, never the photo")
    func halfTapped() {
        let log = ComponentLog()
        var selection = 0
        Look.tap(.trailing, selection: &selection, count: 3, events: ProfilePhotoGalleryEvents(log: log.log))
        #expect(selection == 1)
        Look.tap(.leading, selection: &selection, count: 3, events: ProfilePhotoGalleryEvents(log: log.log))
        #expect(selection == 0)
        #expect(log.written == [Written(.info, "halfTapped side=trailing"), Written(.info, "halfTapped side=leading")])
    }

    @Test("The halves are VoiceOver's to skip: the indicator pages by a swipe up or down")
    func accessibility() {
        #expect(Look.halvesAccessibility == .hidden)
        let gallery = ProfilePhotoGallery(Self.photos, selection: .constant(0))
        let applied = AppliedAccessibilityReading.values(in: gallery.frame(width: 300, height: 400))
        #expect(applied.contains(CarouselLook.accessibility(title: Text(ProductGalleryLook.titleWords))))
        #expect(applied.contains(Look.halvesAccessibility))
    }

    @Test(
        "It draws in each direction, in every theme, on a visible photo and a hidden one",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            ProfilePhotoGallery(Self.photos, selection: .constant(0)).padding(20),
            width: 340,
            height: 440,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            ProfilePhotoGallery(
                Self.photos,
                selection: .constant(2),
                access: .locked,
                message: Text(verbatim: "Asha shares her photos on request"),
                requestTitle: Text(verbatim: "Request photos")
            ) {}
            .padding(20),
            width: 340,
            height: 440,
            family: family,
            direction: direction
        )
    }
}
