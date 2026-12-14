import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct MediaThumbnailTests {
    static let photo = ImageReference(id: "photo-1", accessibilityLabel: Text(verbatim: "A beach"))
    static let video = MediaThumbnail.Kind.video(length: .seconds(62))

    @Test("VoiceOver reads a photo or a video by its kind, a video's length in words, and a view-once item's state")
    func words() {
        let photo = MediaThumbnailLook.accessibility(kind: .photo, viewOnce: nil)
        #expect(AccessibilityWords(photo).label == "Photo")
        #expect(photo.value == nil)
        #expect(photo.traits.contains(.isButton))
        #expect(photo.activation != nil)
        let video = MediaThumbnailLook.accessibility(kind: Self.video, viewOnce: nil)
        #expect(AccessibilityWords(video).label == "Video")
        #expect(AccessibilityWords(video).value == "1 minute, 2 seconds")
        let unopened = MediaThumbnailLook.accessibility(kind: .photo, viewOnce: .unopened)
        #expect(AccessibilityWords(unopened).value == "View once")
        #expect(unopened.activation != nil)
        // Once opened, a view-once item can't be opened again: it reads as opened, and isn't a button.
        let opened = MediaThumbnailLook.accessibility(kind: .photo, viewOnce: .opened)
        #expect(AccessibilityWords(opened).value == "Opened")
        #expect(!opened.traits.contains(.isButton))
        #expect(opened.activation == nil)
        let applied = AppliedAccessibilityReading.values(
            in: MediaThumbnail(Self.photo, kind: Self.video) {}.frame(width: 200, height: 200)
        )
        #expect(applied.contains(video))
    }

    @Test("A video's length shows as the clock does, and a view-once item's word follows its state")
    func shown() {
        #expect(MediaThumbnail.Kind.photo.contentKind == .photo)
        #expect(Self.video.contentKind == .video(.seconds(62)))
        #expect(String(localized: MediaThumbnailLook.viewOnceWords) == "View once")
        #expect(String(localized: MediaThumbnailLook.openedWords) == "Opened")
        #expect(MediaThumbnailLook.isOpenable(viewOnce: nil))
        #expect(MediaThumbnailLook.isOpenable(viewOnce: .unopened))
        #expect(!MediaThumbnailLook.isOpenable(viewOnce: .opened))
    }

    @Test("A tap, or VoiceOver's activation, opens it, written at info by kind, never the image")
    func opening() throws {
        let log = ComponentLog()
        var opened = 0
        try DrawnAccessibility(
            MediaThumbnail(Self.photo, kind: Self.video) { opened += 1 }
                .frame(width: 200, height: 200)
                .log(log.log)
        )
        .activate(where: { $0.traits.contains(.isButton) && $0.element == .ignoringParts })
        #expect(opened == 1)
        #expect(log.written.filter { $0.level == .info } == [LogCoverageTests.Written(.info, "opened kind=video")])
        let viewOnce = ComponentLog()
        MediaThumbnailLook.open(kind: .photo, viewOnce: .unopened, events: MediaThumbnailEvents(log: viewOnce.log)) {}
        #expect(viewOnce.written == [LogCoverageTests.Written(.info, "opened kind=photo viewOnce=true")])
    }

    @Test(
        "It draws inside its frame in every theme and direction: ready, moving, view once and opened",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let views: [AnyView] = [
            AnyView(MediaThumbnail(Self.photo, kind: Self.video, timestamp: TimestampLine(.now, onMedia: true)) {}),
            AnyView(MediaThumbnail(Self.photo, transfer: .transferring(progress: 0.4)) {}),
            AnyView(MediaThumbnail(nil, viewOnce: .unopened) {}),
            AnyView(MediaThumbnail(nil, kind: Self.video, viewOnce: .opened) {})
        ]
        for view in views {
            try ComponentDirection.expectDraws(view, width: 200, height: 200, family: family, direction: direction)
        }
    }

    @Test(
        "A view-once item's words show whole at the largest sizes, inside it",
        arguments: ScriptRenderingTests.textSizes
    )
    func largestText(textSize: DynamicTypeSize) throws {
        for viewOnce in [MediaThumbnail.ViewOnce.unopened, .opened] {
            try ComponentScripts.expectInside(
                MediaThumbnail(nil, viewOnce: viewOnce) {},
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        }
    }

    @Test("Its marks' padding comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(MediaThumbnailTokens().padding(in: theme) == theme.spacing.xSmall)
        #expect(MediaThumbnailTokens(padding: 6).padding(in: theme)
            == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
