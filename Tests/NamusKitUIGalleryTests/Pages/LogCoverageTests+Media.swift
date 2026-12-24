import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    // MARK: - Driving the paging, quotes, link previews, thumbnails and scans, as ``drive(_:into:)`` asks

    /// A page the carousel's drive shows.
    private struct DrivenPage: Identifiable {
        let id: String
    }

    /// Draws a ``Carousel``, then settles it as a person's swipe and the app's change of page do, through the seam its
    /// scroll calls once it comes to rest. Then draws one that moves on by itself, as Reduce Motion comes on, and
    /// pauses and plays it through the seam its button calls. Its indicator and its button write their own taps.
    static func driveCarousel(_ log: Log) -> [Written] {
        let pages = [DrivenPage(id: appText), DrivenPage(id: "b")]
        _ = Stage(Carousel(appText, pages, selection: .constant(0)) { Text(verbatim: $0.id) }.log(log))
        let selection = HeldValue(0)
        let events = CarouselEvents(log: log)
        CarouselLook.arrive(CarouselArrival(page: 1, byPerson: true), selection: selection.binding, events: events)
        CarouselLook.arrive(CarouselArrival(page: 0, byPerson: false), selection: selection.binding, events: events)
        func moving(reducesMotion: Bool) -> some View {
            Carousel(appText, pages, selection: .constant(0), autoAdvance: .seconds(5)) { Text(verbatim: $0.id) }
                .environment(\.forcedAccessibility, reducesMotion ? .reducesMotion : [])
                .log(log)
        }
        let stage = Stage(moving(reducesMotion: false))
        stage.show(moving(reducesMotion: true))
        let stop = HeldValue<CarouselStop?>(nil)
        CarouselLook.togglePlaying(stop.binding, events: events)
        CarouselLook.togglePlaying(stop.binding, events: events)
        return [
            Written(.debug, "settled page=1"),
            Written(.info, "swiped page=1"),
            Written(.debug, "settled page=0"),
            Written(.debug, "autoAdvance isOn=true"),
            Written(.debug, "autoAdvance isOn=false reason=settings"),
            Written(.info, "paused"),
            Written(.info, "played")
        ]
    }

    /// Draws a ``QuoteBlock`` of the app's words, then taps it through the seam its button calls.
    static func driveQuoteBlock(_ log: Log) -> [Written] {
        let quote = QuoteSummary(
            author: Text(verbatim: appText),
            colorSeed: appText,
            content: .available(kind: .text, excerpt: Text(verbatim: appText))
        )
        _ = Stage(QuoteBlock(quote) {}.log(log))
        QuoteBlockLook.tap(events: QuoteBlockEvents(log: log)) {}
        return [Written(.info, "tapped")]
    }

    /// Draws a compact ``LinkCard`` titled with the app's words, then opens it and removes it through the seams its
    /// buttons call.
    static func driveLinkCard(_ log: Log) -> [Written] {
        guard let url = URL(string: "https://example.com/page"), let destination = LinkDestination(url: url) else {
            return []
        }
        let words = Text(verbatim: appText)
        let link = LinkSummary(destination: destination, title: words, detail: words)
        _ = Stage(LinkCard(link, style: .compact) {}.log(log))
        let events = LinkCardEvents(log: log)
        LinkCardLook.open(link, with: OpenURLAction { _ in .handled }, events: events)
        LinkCardLook.remove(events: events) {}
        return [Written(.info, "tapped"), Written(.info, "removed")]
    }

    /// Draws a ``MediaThumbnail`` of a video, then opens it, and a view-once photo, through the seam its button calls.
    /// Its image and its overlay write their own loads and taps.
    static func driveMediaThumbnail(_ log: Log) -> [Written] {
        let video = GalleryItem.Kind.video(length: .seconds(5))
        _ = Stage(MediaThumbnail(ImageReference(id: appText), kind: video) {}.log(log))
        let events = MediaThumbnailEvents(log: log)
        MediaThumbnailLook.open(kind: video, viewOnce: nil, events: events) {}
        MediaThumbnailLook.open(kind: .photo, viewOnce: .unopened, events: events) {}
        return [Written(.info, "opened kind=video"), Written(.info, "opened kind=photo viewOnce=true")]
    }

    /// Draws ``MediaControls`` as a video plays, then as it fails, and runs what its buttons and its scrubber call:
    /// play, try again, pause, a seek, mute and picture in picture. Its buttons and its scrubber write their own taps
    /// and adjustments.
    static func driveMediaControls(_ log: Log) -> [Written] {
        func controls(_ state: PlaybackState) -> some View {
            MediaControls(
                state: state,
                position: .constant(.seconds(12)),
                duration: .seconds(62),
                isMuted: .constant(false),
                onPlay: {},
                onPause: {},
                onPictureInPicture: {}
            )
            .log(log)
        }
        let stage = Stage(controls(.playing))
        stage.show(controls(.failed))
        let events = MediaControlsEvents(log: log)
        MediaControlsLook.play(state: .paused, events: events) {}
        MediaControlsLook.play(state: .failed, events: events) {}
        MediaControlsLook.pause(events: events) {}
        MediaControlsLook.seek(HeldValue(Duration.seconds(12)).binding, to: 400, events: events)
        MediaControlsLook.toggleMute(HeldValue(false).binding, events: events)
        MediaControlsLook.pictureInPicture(events: events) {}
        return [
            Written(.debug, "stateChanged state=failed"), Written(.warning, "playbackFailed"),
            Written(.info, "playTapped"), Written(.info, "retryTapped"), Written(.info, "pauseTapped"),
            Written(.info, "seeked to=longer"), Written(.info, "muteToggled to=on"),
            Written(.info, "pictureInPictureTapped")
        ]
    }

    /// Draws a ``ZoomableImage``, which writes that it showed, then ends a pinch, a double tap and a key's zoom, puts
    /// it back to fitting as it leaves view, and closes it, through the seams its gestures, its scroll view's geometry
    /// and its keys call. Its image writes its own loads.
    static func driveZoomableImage(_ log: Log) -> [Written] {
        _ = Stage(ZoomableImage(ImageReference(id: appText)) {}.frame(width: 300, height: 400).log(log))
        let events = ZoomableImageEvents(log: log)
        events.ended(.pinch, from: .fit, at: ZoomGeometry(scale: 3, offset: .zero))
        events.ended(.doubleTap, from: .upToFourTimes, at: .fit)
        events.ended(.keyboard, from: .fit, at: ZoomGeometry(scale: 2, offset: .zero))
        events.fittedOutOfView()
        ZoomableImageLook.dismiss(.swipe, events: events) {}
        return [
            Written(.notice, "shown"), Written(.debug, "scale band=upToFourTimes"),
            Written(.info, "zoomed band=upToFourTimes source=pinch"),
            Written(.info, "zoomed band=fit source=doubleTap"), Written(.info, "zoomed band=upToTwice source=keyboard"),
            Written(.debug, "fitted reason=leftView"), Written(.notice, "dismissed source=swipe")
        ]
    }
}

extension LogCoverageTests {
    /// Draws a ``ProductGallery``, then taps a small picture, opens the photos full screen and closes them, and asks
    /// for a video and a model, through the seams its strip, its pages and its full-screen view call. Its pages,
    /// indicator, pictures and zoom write their own.
    static func driveProductGallery(_ log: Log) -> [Written] {
        let items = [
            GalleryItem(id: appText, image: ImageReference(id: appText)),
            GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(5))),
            GalleryItem(id: "room", image: ImageReference(id: "room"), kind: .model(label: Text(verbatim: appText)))
        ]
        _ = Stage(ProductGallery(items, selection: .constant(0)).frame(width: 300, height: 400).log(log))
        let events = ProductGalleryEvents(log: log)
        let selection = HeldValue(0)
        var moves = PositionMoves()
        ProductGalleryLook.tapThumbnail(1, selection: selection.binding, events: events, moves: &moves)
        ProductGalleryLook.open(items[1], in: items, onPlayVideo: nil, events: events) {}
        events.fullScreenDismissed()
        ProductGalleryLook.open(items[1], in: items, onPlayVideo: { _ in }, events: events, showFullScreen: {})
        ProductGalleryLook.open(
            items[2],
            in: items,
            onPlayVideo: nil,
            onOpenModel: { _ in },
            events: events,
            showFullScreen: {}
        )
        return [
            Written(.info, "thumbnailTapped index=1"),
            Written(.notice, "fullScreenShown index=1"),
            Written(.notice, "fullScreenDismissed"),
            Written(.info, "videoTapped index=1"),
            Written(.info, "modelTapped index=2")
        ]
    }
}

extension LogCoverageTests {
    /// Draws a ``MediaViewer``, which writes that it showed, then hides its bars, taps an action and a gallery's small
    /// picture, rests on the next page and closes it, through the seams its taps, its pages and its closings call. Its
    /// pages, photos and caption write their own.
    static func driveMediaViewer(_ log: Log) -> [Written] {
        let items = [
            MediaViewerItem(
                GalleryItem(id: appText, image: ImageReference(id: appText)),
                caption: Text(verbatim: appText)
            ),
            MediaViewerItem(GalleryItem(id: "clip", image: nil, kind: .video(length: .seconds(5))))
        ]
        _ = Stage(MediaViewer(items, selection: .constant(0)) {}.frame(width: 300, height: 600).log(log))
        let events = MediaViewerEvents(log: log)
        let shown = HeldValue(true)
        MediaViewerLook.toggleChrome(shown.binding, assistiveTechnologyRuns: false, events: events)
        MediaViewerLook.tap(
            MediaViewerAction(Text(verbatim: appText), kind: .share, systemImage: "square.and.arrow.up") { _ in },
            index: 0,
            events: events
        )
        var moves = PositionMoves()
        MediaViewerLook.tapThumbnail(
            1,
            of: MediaViewerPages(items, showing: 0),
            selection: HeldValue(0).binding,
            events: events,
            moves: &moves
        )
        events.page(index: 1)
        MediaViewerLook.dismiss(.closeButton, events: events) {}
        return [
            Written(.notice, "shown index=0 count=2"), Written(.info, "chromeToggled shown=false"),
            Written(.info, "actionTapped kind=share index=0"), Written(.info, "thumbnailTapped index=1"),
            Written(.debug, "page index=1"), Written(.notice, "dismissed reason=closeButton")
        ]
    }

    /// Draws a ``MediaGrid`` of one section, which writes its heading as it shows (a lazy grid makes several headings
    /// in no promised order), then opens an item, ticks one of the second section and asks for more through the seams
    /// its tiles call, and returns what it writes. Its tiles write their own.
    static func driveMediaGrid(_ log: Log) -> [Written] {
        let sections = [
            MediaGrid.Section(
                id: appText,
                title: Text(verbatim: appText),
                items: [GalleryItem(id: appText, image: ImageReference(id: appText))]
            ),
            MediaGrid.Section(
                id: "later",
                title: Text(verbatim: appText),
                items: [GalleryItem(id: "clip", image: nil, kind: .video(length: .seconds(5)))]
            )
        ]
        _ = Stage(MediaGrid(Array(sections.prefix(1))) { _ in }.frame(width: 300).log(log))
        let events = MediaGridEvents(log: log)
        MediaGridLook.open(appText, in: sections, events: events) { _ in }
        let selection = HeldValue<Set<GalleryItem.ID>>([])
        MediaGridLook.toggle("clip", in: sections, selection: selection.binding, events: events)
        MediaGridLook.askForMore(sections: sections.count, events: events) {}
        return [
            Written(.debug, "section index=0"),
            Written(.info, "opened index=0"), Written(.info, "toggled isOn=true index=1"),
            Written(.debug, "needsMore sections=2")
        ]
    }

    /// Draws a ``ThumbnailStrip`` titled with the app's text, its item named by it, then opens the picture and asks
    /// for all of them through the seams its row, its heading and the count over its last picture call, and returns
    /// what it writes. Its heading and its picture write their own.
    static func driveThumbnailStrip(_ log: Log) -> [Written] {
        let items = [GalleryItem(id: appText, image: ImageReference(id: appText))]
        let strip = ThumbnailStrip(Text(verbatim: appText), items: items, onOpen: { _ in }, onSeeAll: {})
        _ = Stage(strip.frame(width: 300).log(log))
        let events = ThumbnailStripEvents(log: log)
        ThumbnailStripLook.open(0, in: items, events: events) { _ in }
        ThumbnailStripLook.seeAll(events: events) {}
        ThumbnailStripLook.openMore(events: events) {}
        return [
            Written(.info, "thumbnailTapped index=0"), Written(.info, "seeAllTapped"), Written(.info, "overflowTapped")
        ]
    }

    /// Draws a ``ScanOverlay`` over a thing found named by the app's text, as it aims, finds it and then finds nothing,
    /// then chooses it and tries again through the seams its buttons call, and returns what it writes.
    static func driveScanOverlay(_ log: Log) -> [Written] {
        let area = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.25)
        let found = [ScanOverlay.Found(id: appText, area: area, name: Text(verbatim: appText))]
        func overlay(_ phase: ScanOverlay.Phase) -> some View {
            ScanOverlay(phase: phase, found: found, selection: .constant(nil), hint: Text(verbatim: appText)) {}
                .frame(width: 300, height: 400)
                .environment(\.announcer, Announcer { _ in })
                .log(log)
        }
        let stage = Stage(overlay(.aiming))
        stage.show(overlay(.found))
        stage.show(overlay(.notFound))
        let events = ScanOverlayEvents(log: log)
        let chosen = HeldValue<String?>(nil)
        ScanOverlayLook.choose(found[0], at: 0, selection: chosen.binding, events: events)
        ScanOverlayLook.retry(events: events) {}
        return [
            Written(.debug, "appeared phase=aiming"),
            Written(.debug, "phaseChanged phase=found"),
            Written(.debug, "phaseChanged phase=notFound"),
            Written(.info, "chosen index=0"),
            Written(.info, "retryTapped")
        ]
    }

    /// Draws ``CaptureControls`` over a preview of the app's text, with a capture named by it, then hides them as an
    /// app does; moves the flash on, chooses video, and closes, flips and opens the capture through the seams its
    /// buttons, choice and row call; and returns what it writes. Its shutter, buttons and capture write their own.
    static func driveCaptureControls(_ log: Log) -> [Written] {
        let items = [GalleryItem(id: appText, image: ImageReference(id: appText))]
        let flash = HeldValue(FlashMode.off)
        let mode = HeldValue(CaptureMode.photo)
        func controls(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                CaptureControls(
                    isRecording: .constant(false),
                    mode: mode.binding,
                    flash: flash.binding,
                    recent: items,
                    onPhoto: {},
                    onVideoStart: {},
                    onVideoStop: {},
                    onFlip: {},
                    onOpenRecent: { _ in },
                    onClose: {},
                    preview: { Text(verbatim: appText) }
                )
                .frame(width: 390, height: 700)
                .log(log)
            }
        }
        let stage = Stage(controls(isShown: true))
        stage.show(controls(isShown: false))
        let events = CaptureControlsEvents(log: log)
        CaptureControlsLook.cycleFlash(flash.binding, events: events)
        CaptureControlsLook.modeBinding(mode.binding, events: events).wrappedValue = .video
        CaptureControlsLook.close(events: events) {}
        CaptureControlsLook.flip(events: events) {}
        CaptureControlsLook.openRecent(0, in: items, events: events) { _ in }
        return [
            Written(.notice, "shown"),
            Written(.notice, "dismissed"),
            Written(.info, "flashChosen mode=on"),
            Written(.info, "modeChosen mode=video"),
            Written(.info, "closeTapped"),
            Written(.info, "flipTapped"),
            Written(.info, "recentOpened index=0")
        ]
    }

    /// Draws a ``StoryViewer`` whose names, identifiers and items are the app's text, paused from the start as
    /// VoiceOver runs, then moves it on, back and to the next story and swipes it closed through the seams its touches
    /// and VoiceOver's actions call, plays an item and the last one out through the seam its clock calls, and returns
    /// what it writes.
    static func driveStoryViewer(_ log: Log) -> [Written] {
        let date = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let stories = [
            Story(id: appText, name: appText, items: [appText, "b"].map { Story.Item(id: $0, date: date) }),
            Story(id: "second", name: appText, items: [Story.Item(id: "c", date: date)])
        ]
        var position = Story.Position(story: appText)
        let viewer = StoryViewer(stories, position: .constant(position)) { _, item in
            Text(verbatim: item.id)
        } onPauseChange: { _ in
        } onDismiss: {
        }
        _ = Stage(viewer.frame(width: 390, height: 700).environment(\.assistiveTechnologyOverride, true).log(log))
        let events = StoryViewerEvents(log: log)
        let moves: [(StoryViewerLook.Touch, ActionSource)] = [
            (.next, .gesture), (.previous, .accessibilityAction), (.nextStory, .gesture), (.dismiss, .gesture)
        ]
        for (touch, source) in moves {
            let step = StoryViewerLook.perform(touch, source: source, from: position, in: stories, events: events)
            if case .show(let next) = step {
                position = next
            }
        }
        let first = StoryViewerLook.ItemKey(story: appText, item: appText)
        _ = StoryViewerLook.playedOut(first, from: Story.Position(story: appText), in: stories, events: events)
        let last = StoryViewerLook.ItemKey(story: "second", item: "c")
        _ = StoryViewerLook.playedOut(last, from: Story.Position(story: "second"), in: stories, events: events)
        return [
            Written(.notice, "storyShown index=0"),
            Written(.debug, "item index=0 count=2"),
            Written(.debug, "paused isOn=true"),
            Written(.info, "advanced source=gesture"),
            Written(.info, "wentBack source=accessibilityAction"),
            Written(.info, "storySwiped direction=next"),
            Written(.notice, "dismissed reason=swipe"),
            Written(.debug, "playedOut"),
            Written(.notice, "dismissed reason=playedOut")
        ]
    }
}
