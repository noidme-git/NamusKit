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

    /// The halves lay over every visible photo, a failed one's too: a tap meant to load it again paged instead.
    @Test("A photo that failed keeps its button that loads it again: the halves give way to it, and to nothing else")
    func failedPhoto() async {
        #expect(!Look.showsHalves(at: .failed), "a tap reaches the failed placeholder")
        for stage in [LoadedImageStage.loading, .loaded, .empty, .concealed] {
            #expect(Look.showsHalves(at: stage), "\(stage): a tap pages")
        }
        // A page drawn on its own: the gallery's pages scroll in a lazy stack, which a drawing off screen leaves empty.
        func failed(_ view: some View) async -> [ViewAccessibility] {
            let drawn = DrawnAccessibility(view.frame(width: 300, height: 400).imageLoader(FakeImageLoader(.failure)))
            // The load runs in the photo's task, which a yield lets finish; the next drawing shows how it ended.
            for _ in 0..<20 where !drawn.applied.contains(LoadedImageLook.retryAccessibility) {
                await Task.yield()
                drawn.redraw()
            }
            return drawn.applied
        }
        let image = ImageReference(id: "first")
        let page = await failed(ProfilePhotoPage(image: image) { _ in })
        let alone = await failed(LoadedImage(image))
        #expect(page.contains(LoadedImageLook.retryAccessibility), "the failed photo's own button")
        #expect(page == alone, "and nothing over it: the halves gave way")
    }

    /// A concealed page had no halves: tapping through [visible, concealed, visible] stopped on the hidden photo, which
    /// took no taps, in a card that pages by taps alone.
    @Test("Every page takes the halves, a concealed one's too: each draws them over what it shows alone")
    func halvesOnEveryPage() {
        let message = Text(verbatim: "Asha shares her photos on request")
        let requestTitle = Text(verbatim: "Request photos")
        let photos: [ProfileSummary.Photo] = [
            .visible(id: "first", image: ImageReference(id: "first")),
            .concealed(id: "second", preview: ImageReference(id: "blurred")),
            .visible(id: "third", image: ImageReference(id: "third"))
        ]
        let gallery = ProfilePhotoGallery(
            photos,
            selection: .constant(1),
            message: message,
            requestTitle: requestTitle
        ) {}
        let events = ProfilePhotoGalleryEvents(log: ComponentLog().log)
        func applied(_ view: some View) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(in: view.frame(width: 300, height: 400))
        }
        for photo in photos {
            let page = applied(gallery.page(photo, events: events))
            let alone = switch photo {
            case .visible(_, let image):
                applied(LoadedImage(image))
            case .concealed(_, let preview):
                applied(GatedContent(
                    state: .locked,
                    reason: .request,
                    message: message,
                    actionTitle: requestTitle,
                    action: {},
                    content: { LoadedImage(nil, preview: preview) }
                ))
            }
            #expect(page.count == alone.count + 1, "\(photo.id): one more, the halves")
            #expect(
                page.filter { $0 == Look.halvesAccessibility }.count
                    == alone.filter { $0 == Look.halvesAccessibility }.count + 1,
                "\(photo.id): the halves"
            )
        }
    }

    @Test("A concealed photo's halves end where the hidden photo ends, above its message and its button")
    func halvesAboveTheButton() throws {
        final class Found {
            var hidden: CGRect?
        }
        let found = Found()
        let gate = GatedContent(
            state: .locked,
            reason: .request,
            message: Text(verbatim: "Asha shares her photos on request"),
            actionTitle: Text(verbatim: "Request photos"),
            action: {},
            content: { LoadedImage(nil, preview: ImageReference(id: "blurred")) }
        )
        .frame(width: 300, height: 400)
        .overlayPreferenceValue(GatedContentBounds.self) { anchor in
            GeometryReader { proxy -> Color in
                found.hidden = anchor.map { proxy[$0] }
                return Color.clear
            }
        }
        _ = ImageRenderer(content: gate.theme(.glass)).cgImage
        let hidden = try #require(found.hidden, "the gate says where its content sits")
        #expect(hidden.height > 0, "the hidden photo shows")
        #expect(hidden.maxY + HitArea.minimumSize <= 400, "the message and the button's row lie under it: \(hidden)")
    }

    @Test("A profile with no photos shows the empty placeholder in their place: in its gallery, its card and its tile")
    func noPhotos() {
        let placeholder = ImagePlaceholder.Reason.empty.accessibility(label: nil)
        let profile = ProfileSummary(id: "p2", name: "Ravi")
        let gallery = ProfilePhotoGallery([], selection: .constant(0))
        #expect(AppliedAccessibilityReading.values(in: gallery.frame(width: 300, height: 400)).contains(placeholder))
        let card = ProfileCard(profile).frame(width: 300, height: 420)
        #expect(AppliedAccessibilityReading.values(in: card).contains(placeholder))
        let tile = ProfileTile(profile) {}.frame(width: 180)
        #expect(AppliedAccessibilityReading.values(in: tile).contains(placeholder), "the one rule the tile follows")
    }

    @Test("The halves are VoiceOver's to skip: the indicator pages by a swipe up or down")
    func accessibility() {
        #expect(Look.halvesAccessibility == .hidden)
        let gallery = ProfilePhotoGallery(Self.photos, selection: .constant(0))
        let applied = AppliedAccessibilityReading.values(in: gallery.frame(width: 300, height: 400))
        #expect(applied.contains(CarouselLook.accessibility(title: Text(KitWords.photos))))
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
