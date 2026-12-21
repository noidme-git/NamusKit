import SwiftUI

/// The samples of the components a camera screen and a conversation's media are made of: the shutter, idle, recording
/// with its progress, and disabled; pages with dots or segments; a photo's or a video's thumbnail, ready, moving, view
/// once and opened; a video's controls, paused and failed; a photo to zoom; a product's gallery; photos full screen,
/// with their bars, and a view-once photo alone; albums of three and of six; a conversation's photos and videos by
/// month, opening or selecting; its latest under a heading that counts them all, with See all; a camera's controls,
/// ready and recording; and people's updates full screen, the second of three showing, with a footer.
enum MediaSample: String, CaseIterable {
    case shutterButton
    case shutterButtonRecording
    case shutterButtonDisabled
    case carousel
    case carouselSegments
    case mediaThumbnail
    case mediaThumbnailVideo
    case mediaThumbnailMoving
    case mediaThumbnailViewOnce
    case mediaThumbnailOpened
    case mediaControls
    case mediaControlsFailed
    case zoomableImage
    case productGallery
    case mediaViewer
    case mediaViewerViewOnce
    case mediaMosaic
    case mediaMosaicThree
    case mediaGrid
    case mediaGridSelecting
    case thumbnailStrip
    case captureControls
    case captureControlsRecording
    case storyViewer
}

/// One of the media samples, drawn over a stand-in for the camera's preview, with the theme above it.
struct MediaSampleView: View {
    let sample: MediaSample

    var body: some View {
        switch sample {
        case .shutterButton:
            MediaBackdrop {
                ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
            }
        case .shutterButtonRecording:
            MediaBackdrop {
                ShutterButton(isRecording: .constant(true), recordingProgress: 0.4) {} onVideoStart: {} onVideoStop: {}
            }
        case .shutterButtonDisabled:
            MediaBackdrop {
                ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
                    .disabled(true)
            }
        case .carousel:
            pages(style: .dots)
        case .carouselSegments:
            pages(style: .segments(progress: 0.4))
        case .mediaThumbnail:
            thumbnail(MediaThumbnail(Self.photo, date: Self.moment, status: .read) {})
        case .mediaThumbnailVideo:
            thumbnail(MediaThumbnail(Self.photo, kind: Self.video, date: Self.moment, status: .read) {})
        case .mediaThumbnailMoving:
            thumbnail(MediaThumbnail(Self.photo, kind: Self.video, transfer: .transferring(progress: 0.4)) {})
        case .mediaThumbnailViewOnce:
            MediaThumbnail(nil, viewOnce: .unopened, date: Self.moment) {}
                .frame(width: Self.width)
        case .mediaThumbnailOpened:
            MediaThumbnail(nil, viewOnce: .opened, date: Self.moment) {}
                .frame(width: Self.width)
        case .mediaControls:
            controls(.paused)
        case .mediaControlsFailed:
            controls(.failed)
        case .zoomableImage:
            ZoomableImage(Self.photo) {}
                .frame(width: Self.width, height: Self.width * 4 / 3)
        case .productGallery:
            ProductGallery(Self.galleryItems, selection: .constant(0)) { _ in }
                .frame(width: Self.width, height: Self.width * 4 / 3)
        case .mediaViewer:
            MediaViewer(Self.viewerItems, selection: .constant(0), actions: Self.viewerActions) {}
                .frame(width: Self.width, height: Self.width * 16 / 9)
        case .mediaViewerViewOnce:
            MediaViewer(Self.viewerItems, selection: .constant(1), actions: Self.viewerActions) {}
                .frame(width: Self.width, height: Self.width * 16 / 9)
        case .mediaMosaic, .mediaMosaicThree:
            MediaMosaic(Self.album(sample == .mediaMosaic ? 6 : 3)) { _ in }
                .frame(width: Self.width)
        case .mediaGrid:
            MediaGrid(Self.months) { _ in }
                .frame(width: Self.width + 80)
        case .mediaGridSelecting:
            MediaGrid(Self.months, selection: .constant(["album-1"])) { _ in }
                .frame(width: Self.width + 80)
        case .thumbnailStrip:
            ThumbnailStrip(
                Text(verbatim: "Media, links and docs"),
                count: 24,
                items: Self.album(5),
                onOpen: { _ in },
                onSeeAll: {}
            )
            .frame(width: Self.width + 80)
        case .captureControls:
            CaptureSample(isRecording: false)
                .frame(width: Self.width + 80, height: (Self.width + 80) * 16 / 9)
        case .captureControlsRecording:
            CaptureSample(isRecording: true)
                .frame(width: Self.width + 80, height: (Self.width + 80) * 16 / 9)
        case .storyViewer:
            StorySample()
                .frame(width: Self.width + 80, height: (Self.width + 80) * 16 / 9)
        }
    }

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let pageNames = ["Front", "Side", "Back"].map(MediaSamplePage.init)
    static let photo = ImageReference(id: "sample-photo", accessibilityLabel: Text(verbatim: "A beach at dusk"))
    private static let video = GalleryItem.Kind.video(length: .seconds(42))
    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the dated samples draw the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    private static let width: CGFloat = 240
    /// A product's two photos and a video.
    static let galleryItems = [
        GalleryItem(id: "front", image: photo),
        GalleryItem(id: "side", image: ImageReference(id: "sample-side")),
        GalleryItem(id: "clip", image: ImageReference(id: "sample-clip"), kind: .video(length: .seconds(42)))
    ]

    /// A photo a person sent, with their name, the time and a caption, and a view-once photo after it.
    static let viewerItems = [
        MediaViewerItem(
            GalleryItem(id: "beach", image: photo),
            author: Text(verbatim: "Asha"),
            date: moment,
            caption: Text(verbatim: "The tide was out all morning")
        ),
        MediaViewerItem(GalleryItem(id: "once", image: ImageReference(id: "sample-once")), access: .viewOnce)
    ]
    /// An album of `count` items sent together: photos, and a video third.
    static func album(_ count: Int) -> [GalleryItem] {
        (0..<count).map { index in
            GalleryItem(
                id: "album-\(index)",
                image: ImageReference(id: "sample-album-\(index)"),
                kind: index == 2 ? video : .photo
            )
        }
    }

    /// A conversation's photos and videos in two months: an album of five in December, a photo in November.
    static let months = [
        MediaGrid.Section(id: "december", title: Text(verbatim: "December 2026"), items: album(5)),
        MediaGrid.Section(
            id: "november",
            title: Text(verbatim: "November 2026"),
            items: [GalleryItem(id: "hills", image: ImageReference(id: "sample-hills"))]
        )
    ]

    /// Forward, which a view-once photo doesn't offer, and Delete.
    private static let viewerActions = [
        MediaViewerAction(
            Text(verbatim: "Forward"),
            kind: .forward,
            systemImage: "arrowshape.turn.up.forward"
        ) { _ in },
        MediaViewerAction(Text(verbatim: "Delete"), kind: .delete, systemImage: "trash", role: .destructive) { _ in }
    ]

    /// Three pages of a product's photos, the second showing, under an indicator in `style`.
    private func pages(style: PageIndicator.Style) -> some View {
        Carousel(Text(verbatim: "Photos"), Self.pageNames, selection: .constant(1), style: style) { page in
            Text(verbatim: page.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .surface(.card)
        }
        .frame(width: Self.width, height: Self.width * 3 / 4)
    }

    /// A video's controls in `state`, 12 seconds into 1 minute 2 seconds, over a stand-in for the video.
    private func controls(_ state: PlaybackState) -> some View {
        MediaBackdrop {
            MediaControls(
                state: state,
                position: .constant(.seconds(12)),
                duration: .seconds(62),
                isMuted: .constant(false),
                onPlay: {},
                onPause: {},
                onPictureInPicture: {}
            )
            .frame(width: Self.width + 80)
        }
    }

    /// `thumbnail` in a picture's shape.
    private func thumbnail(_ thumbnail: MediaThumbnail) -> some View {
        thumbnail
            .frame(width: Self.width, height: Self.width * 3 / 4)
    }
}

/// A camera's controls over a stand-in for its preview, with the flash on automatic, close and flip: ready with the
/// last three captures, or recording, 12 seconds in, fixed when it first appears so the time runs on rather than
/// starting again. The recording and the flash are held as an app's state holds them.
private struct CaptureSample: View {
    @State private var isRecording: Bool
    @State private var flash = FlashMode.automatic
    @State private var start = Date.now.addingTimeInterval(-12)

    init(isRecording: Bool) {
        _isRecording = State(initialValue: isRecording)
    }

    var body: some View {
        CaptureControls(
            isRecording: $isRecording,
            recordingStartedAt: isRecording ? start : nil,
            recordingProgress: isRecording ? 0.2 : nil,
            flash: $flash,
            recent: isRecording ? [] : MediaSampleView.album(3),
            onPhoto: {},
            onVideoStart: { start = .now },
            onVideoStop: {},
            onFlip: {},
            onOpenRecent: { _ in },
            onClose: {},
            preview: { MediaBackdrop { Color.clear } }
        )
    }
}

/// People's updates full screen over a stand-in for each item: Asha's three, the second showing, partly played, then
/// Ravi's one, with a footer under them. The position is held as an app's state holds it, so taps move it.
private struct StorySample: View {
    /// Monday, 30 November 2026, 00:53 UTC, as the other dated samples.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    static let stories = [
        Story(
            id: "asha",
            name: "Asha",
            items: (0..<3).map { Story.Item(id: "asha-\($0)", date: moment.addingTimeInterval(Double($0 - 3) * 900)) }
        ),
        Story(id: "ravi", name: "Ravi", items: [Story.Item(id: "ravi-0", date: moment.addingTimeInterval(-7_200))])
    ]

    @State private var position = Story.Position(story: "asha", item: 1)

    var body: some View {
        StoryViewer(Self.stories, position: $position, progress: 0.4) { _ in
        } onDismiss: {
        } content: { _, _ in
            MediaBackdrop { Color.clear }
        } footer: { _ in
            Text(verbatim: "Reply to Asha")
                .textRole(.secondary)
        }
    }
}

/// A page of the carousel samples: its name, which is its identity.
private struct MediaSamplePage: Identifiable {
    let id: String
}
