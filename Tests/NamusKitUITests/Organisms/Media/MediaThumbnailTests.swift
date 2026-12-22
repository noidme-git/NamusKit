import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct MediaThumbnailTests {
    static let photo = ImageReference(id: "photo-1", accessibilityLabel: Text(verbatim: "A beach"))
    static let video = GalleryItem.Kind.video(length: .seconds(62))

    @Test("VoiceOver reads a thumbnail by its kind, then its picture's label and state, and a video's length in words")
    func words() {
        let beach = LoadedImageReading(.loaded, of: Self.photo, hasLoader: true)
        let photo = MediaThumbnailLook.accessibility(kind: .photo, picture: beach)
        #expect(AccessibilityWords(photo).label == "Photo")
        #expect(AccessibilityWords(photo).value == "A beach", "the picture's own label, which the app gave")
        #expect(photo.traits.contains(.isButton))
        #expect(photo.activation != nil)
        #expect(photo.actions.isEmpty)
        let video = MediaThumbnailLook.accessibility(kind: Self.video, picture: beach)
        #expect(AccessibilityWords(video).label == "Video")
        #expect(AccessibilityWords(video).value == "A beach, 1 minute, 2 seconds")
        let loading = LoadedImageReading(.loading, of: Self.photo, hasLoader: true)
        #expect(AccessibilityWords(MediaThumbnailLook.accessibility(kind: .photo, picture: loading)).value
            == "A beach, Loading")
        // A picture the person may not see yet never says what it shows.
        let hidden = LoadedImageReading(.loading, of: nil, hasLoader: true)
        #expect(AccessibilityWords(MediaThumbnailLook.accessibility(kind: .photo, picture: hidden)).value == "Hidden")
        let unlabelled = LoadedImageReading(.loaded, of: ImageReference(id: "photo-2"), hasLoader: true)
        #expect(MediaThumbnailLook.accessibility(kind: .photo, picture: unlabelled).value == nil)
        // The samples have no loader: the picture reads by its label alone.
        let applied = AppliedAccessibilityReading.values(
            in: MediaThumbnail(Self.photo, kind: Self.video) {}.frame(width: 200, height: 200)
        )
        let unloaded = LoadedImageReading(.loading, of: Self.photo, hasLoader: false)
        #expect(applied.contains(MediaThumbnailLook.accessibility(kind: Self.video, picture: unloaded)))
    }

    @Test("A view-once item reads by its kind and its state alone, never its picture's label; once opened, no button")
    func viewOnceWords() {
        let unopened = MediaThumbnailLook.accessibility(kind: .photo, viewOnce: .unopened)
        #expect(AccessibilityWords(unopened).label == "Photo")
        #expect(AccessibilityWords(unopened).value == "View once")
        #expect(unopened.activation != nil)
        // Once opened, a view-once item can't be opened again: it reads as opened, and isn't a button.
        let opened = MediaThumbnailLook.accessibility(kind: .photo, viewOnce: .opened)
        #expect(AccessibilityWords(opened).value == "Opened")
        #expect(!opened.traits.contains(.isButton))
        #expect(opened.activation == nil)
        let applied = AppliedAccessibilityReading.values(in: MediaThumbnail(Self.photo, viewOnce: .unopened) {})
        #expect(applied.contains(unopened))
    }

    @Test("A picture that fails to load says so in the thumbnail, whose Try Again loads it again; a tap still opens it")
    func failedPicture() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        var opened = 0
        let drawn = DrawnAccessibility(
            MediaThumbnail(Self.photo) { opened += 1 }
                .frame(width: 200, height: 200)
                .imageLoader(loader)
                .log(log.log)
        )
        let failed = MediaThumbnailLook.accessibility(
            kind: .photo,
            picture: LoadedImageReading(.failed, of: Self.photo, hasLoader: true)
        )
        // The load runs in the picture's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the thumbnail reads the picture that failed")
        #expect(AccessibilityWords(failed).value == "A beach, Couldn't load")
        #expect(AccessibilityWords(failed).actionNames == ["Try Again"])
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "no button of the picture's own inside")
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the picture again")
        #expect(log.written.filter { $0.level == .info } == [LogCoverageTests.Written(.info, "retryTapped")])
        try drawn.activate { $0.traits.contains(.isButton) && $0.element == .ignoringParts }
        #expect(opened == 1, "a tap on the failed picture opens the item")
    }

    @Test("A view-once item's word follows its state, and once opened it can't be opened again")
    func shown() {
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

    @Test("A video's play mark waits for its transfer to complete; a photo has none")
    func playMark() {
        #expect(MediaThumbnailLook.markSymbol(kind: Self.video, transfer: .complete) == "play.fill")
        #expect(MediaThumbnailLook.markSymbol(kind: .video(length: nil), transfer: .complete) == "play.fill")
        let moving: [TransferState] = [
            .notStarted(byteCount: 2_400_000), .waiting, .transferring(progress: 0.99), .failed, .cancelled
        ]
        for transfer in moving {
            #expect(MediaThumbnailLook.markSymbol(kind: Self.video, transfer: transfer) == nil, "\(transfer)")
        }
        #expect(MediaThumbnailLook.markSymbol(kind: .photo, transfer: .complete) == nil)
    }

    @Test("A view-once item never asks for its picture, though the app passed one; any other item does")
    func viewOnceNeverLoads() async {
        func asked(_ viewOnce: MediaThumbnail.ViewOnce?) async -> Int {
            let loader = FakeImageLoader(.image)
            let drawn = DrawnAccessibility(
                MediaThumbnail(Self.photo, viewOnce: viewOnce) {}
                    .frame(width: 200, height: 200)
                    .imageLoader(loader)
            )
            // A load runs in the image's task, which a yield lets start.
            for _ in 0..<20 where loader.pixelSizes.isEmpty {
                await Task.yield()
                drawn.redraw()
            }
            return loader.pixelSizes.count
        }
        #expect(await asked(nil) > 0, "an item that isn't view once loads its picture")
        #expect(await asked(.unopened) == 0)
        #expect(await asked(.opened) == 0)
    }

    /// The time was a VoiceOver stop of its own after the picture: a photo read "Photo, A beach, button", and only the
    /// next swipe read its time and status.
    @Test("VoiceOver reads the time, its marks and status in the item's one element, and leaves out the line it draws")
    func timeWords() throws {
        let moment = AccessibilityCoverageTests.moment
        let calendar = Calendar(identifier: .gregorian)
        let utc = try #require(TimeZone(identifier: "UTC"))
        let time = TimestampLineLook.spokenWords(
            moment,
            status: .read,
            flags: [.starred, .edited],
            calendar: calendar,
            timeZone: utc
        )
        let full = TimestampFormat.spokenStyle(calendar: calendar, timeZone: utc)
            .locale(Locale(identifier: "en_IN"))
            .format(moment)
        #expect(SpokenList.joined(time)?.spokenWords == "Starred, Edited, \(full), Read")
        let beach = LoadedImageReading(.loaded, of: Self.photo, hasLoader: true)
        let photo = MediaThumbnailLook.accessibility(kind: .photo, picture: beach, time: time)
        #expect(AccessibilityWords(photo).label == "Photo")
        #expect(AccessibilityWords(photo).value == "A beach, Starred, Edited, \(full), Read")
        let unopened = MediaThumbnailLook.accessibility(kind: .photo, viewOnce: .unopened, time: time)
        #expect(AccessibilityWords(unopened).value == "View once, Starred, Edited, \(full), Read")
        let unloaded = LoadedImageReading(.loading, of: Self.photo, hasLoader: false)
        for viewOnce in [nil, MediaThumbnail.ViewOnce.unopened] {
            let applied = AppliedAccessibilityReading.values(
                in: MediaThumbnail(
                    Self.photo,
                    viewOnce: viewOnce,
                    date: moment,
                    status: .read,
                    flags: [.starred, .edited]
                ) {}
                    .frame(width: 200, height: 200)
                    .environment(\.calendar, calendar)
                    .environment(\.timeZone, utc)
            )
            let item = viewOnce.map { MediaThumbnailLook.accessibility(kind: .photo, viewOnce: $0, time: time) }
                ?? MediaThumbnailLook.accessibility(kind: .photo, picture: unloaded, time: time)
            #expect(applied.contains(item), "\(String(describing: viewOnce))")
            // Values are applied inner views first: the line's own, then the one around it that leaves it out.
            let lineLeftOut = zip(applied, applied.dropFirst()).contains {
                $0 == TimestampLineLook.accessibility && $1.isHidden
            }
            #expect(lineLeftOut, "\(String(describing: viewOnce))")
        }
    }

    @Test("It builds its time line from the app's values: over the picture on the shade, a protected item's lock in it")
    func time() {
        let moment = Date(timeIntervalSince1970: 1_796_000_000)
        #expect(MediaThumbnailLook.timestamp(moment, status: .read, flags: [], viewOnce: nil)?.isOnMedia == true)
        #expect(MediaThumbnailLook.timestamp(moment, status: nil, flags: [], viewOnce: .unopened)?.isOnMedia == false)
        #expect(MediaThumbnailLook.timestamp(nil, status: .read, flags: .protected, viewOnce: nil) == nil)
        let lock = ViewAccessibility.reading(.given(Text(TimestampLineLook.protected)), traits: .isImage)
        for viewOnce in [nil, MediaThumbnail.ViewOnce.unopened] {
            let applied = AppliedAccessibilityReading.values(
                in: MediaThumbnail(Self.photo, viewOnce: viewOnce, date: moment, status: .read, flags: .protected) {}
                    .frame(width: 200, height: 200)
            )
            #expect(applied.contains(TimestampLineLook.accessibility))
            #expect(applied.contains(lock), "the lock of a protected item")
        }
        let untimed = MediaThumbnail(Self.photo) {}.frame(width: 200, height: 200)
        #expect(!AppliedAccessibilityReading.values(in: untimed).contains(TimestampLineLook.accessibility))
    }

    @Test(
        "It draws inside its frame in every theme and direction: ready, moving, view once and opened",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let views: [AnyView] = [
            AnyView(MediaThumbnail(Self.photo, kind: Self.video, date: .now, flags: .protected) {}),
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
