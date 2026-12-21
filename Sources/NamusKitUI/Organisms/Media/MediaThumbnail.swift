import NamusKitCore
import SwiftUI

/// A photo or a video in a conversation, a grid or a quote: the picture, which a tap opens, with a play mark and the
/// length on a video, the time and status at its corner, and the controls of a download or an upload over it; or, for
/// a view-once item, its words in the picture's place.
///
/// It fills the frame it's given, so give it the picture's shape, with `aspectRatio(_:contentMode:)` or a frame. The
/// picture loads through ``LoadedImage``, showing the sender's `preview` scaled up and blurred until it's there. Until
/// the transfer is complete, a ``TransferOverlay`` in the middle offers the download, or stops it or tries it again,
/// and the play mark waits for it; the overlay stays in place as the transfer completes, so it writes that it did, and
/// announces it where a person acted on the transfer. Given a `date`, it shows a ``TimestampLine`` with the item's
/// `status` and `flags`, at the picture's corner on the theme's shade over media: a protected item, one kept from
/// forwarding or saving, shows its lock there, with ``TimestampLine/Flags/protected``. A view-once item never shows its
/// picture: before it's opened it shows the kind of item with a "1", and a tap opens it; once opened it says so, and
/// can't be opened again; its time follows its words. It shows no transfer, since there's no picture to show it over:
/// the app loads the item as it opens it. The space between the picture's edges and the marks comes from
/// ``MediaThumbnailTokens``.
///
/// ```swift
/// MediaThumbnail(
///     message.photo,
///     preview: message.preview,
///     transfer: message.transfer,
///     date: message.date,
///     status: message.status,
///     flags: message.isProtected ? .protected : []
/// ) {
///     openViewer(message)
/// } onStartTransfer: {
///     download(message)
/// }
/// .aspectRatio(message.aspectRatio, contentMode: .fit)
/// ```
///
/// - States: a photo or a video; loading, with or without a preview; downloading, uploading, failed or complete;
///   protected; view once, unopened or opened.
/// - Interactions: a tap, or VoiceOver's activation, opens it; VoiceOver's "Try Again" loads a picture that failed to
///   load again; the overlay starts, stops and retries the transfer.
///
/// VoiceOver reads the item as one button: its kind, the picture's label the app gave, why the picture doesn't show
/// yet, "Loading" or "Couldn't load", or "Hidden" alone for one the person may not see yet, a video's length in words,
/// then the time, its marks and status, as "Video, A beach, 1 minute, 2 seconds, Friday, 4 December 2026 at 2:05 PM,
/// Read, button"; "Try Again" is among its actions once the picture failed to load. A view-once item reads as "Photo,
/// View once", or "Photo, Opened", which isn't a button, then its time. The time line it draws is left out, being read
/// in the item, and the overlay's controls read after it, as their own.
///
/// It writes to the log under "ui.media-thumbnail": at info each time a person opens it, with its kind and whether it
/// was view once. Never the image or what it shows; the image and the overlay write their own loads and taps.
///
/// Don't use it for a file that isn't a photo or a video: that's a file card. Don't use it for the full-screen
/// viewer it opens.
///
/// - Made of: a ``LoadedImage`` in a `Button` in the kit's mark style, an ``Icon`` of a play mark, a ``DurationText``
///   on the theme's surface over media, a ``TimestampLine``, a ``TransferOverlay``, and, for a view-once item, an
///   ``Icon`` and its words.
/// - Used by: ``MediaGrid``'s and ``MediaMosaic``'s tiles, ``ProductGallery``'s pages, and an app's photo and video
///   messages and quotes.
public struct MediaThumbnail: View {
    /// Where a view-once item is: opened once, it's gone.
    public enum ViewOnce: Sendable, Hashable {
        /// Not opened yet: a tap opens it, the one time it may be.
        case unopened
        /// Opened already: it can't be opened again.
        case opened
    }

    private let image: ImageReference?
    private let preview: ImageReference?
    private let kind: GalleryItem.Kind
    private let transfer: TransferState
    private let direction: TransferOverlay.Direction
    private let viewOnce: ViewOnce?
    private let date: Date?
    private let status: DeliveryStatus?
    private let flags: TimestampLine.Flags
    private let onOpen: () -> Void
    private let onStartTransfer: () -> Void
    private let onCancelTransfer: () -> Void
    private let onRetryTransfer: () -> Void

    /// Creates a thumbnail of a photo or a video.
    ///
    /// - Parameters:
    ///   - image: The picture; nil for one the person may not see yet, which shows a lock.
    ///   - preview: A small image the sender made, shown scaled up and blurred until the picture is there; none by
    ///     default.
    ///   - kind: A photo, the default, or a video with its length.
    ///   - transfer: How far its download or upload has got; complete by default. A view-once item shows none.
    ///   - direction: Whether the transfer is a download, the default, or an upload.
    ///   - viewOnce: Where a view-once item is; nil, the default, for one that isn't.
    ///   - date: When the item was sent, shown at its corner on the theme's shade over media, or after a view-once
    ///     item's words; nil, the default, for no time, as in a grid.
    ///   - status: How far it has got, for what the person sent, shown beside the time; nil, the default, for anyone
    ///     else's.
    ///   - flags: The marks it carries beside the time, such as ``TimestampLine/Flags/protected``; none by default.
    ///   - onOpen: What a tap does: open the photo or the video.
    ///   - onStartTransfer: What the overlay's download, or send, does.
    ///   - onCancelTransfer: What the overlay's stop does.
    ///   - onRetryTransfer: What the overlay's try again does.
    public init(
        _ image: ImageReference?,
        preview: ImageReference? = nil,
        kind: GalleryItem.Kind = .photo,
        transfer: TransferState = .complete,
        direction: TransferOverlay.Direction = .download,
        viewOnce: ViewOnce? = nil,
        date: Date? = nil,
        status: DeliveryStatus? = nil,
        flags: TimestampLine.Flags = [],
        onOpen: @escaping () -> Void,
        onStartTransfer: @escaping () -> Void = {},
        onCancelTransfer: @escaping () -> Void = {},
        onRetryTransfer: @escaping () -> Void = {}
    ) {
        self.image = image
        self.preview = preview
        self.kind = kind
        self.transfer = transfer
        self.direction = direction
        self.viewOnce = viewOnce
        self.date = date
        self.status = status
        self.flags = flags
        self.onOpen = onOpen
        self.onStartTransfer = onStartTransfer
        self.onCancelTransfer = onCancelTransfer
        self.onRetryTransfer = onRetryTransfer
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @EnvironmentLog private var log
    /// Where the picture's load is, as the picture reports it.
    @State private var picture = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the picture again.
    @State private var retries = 0

    /// The picture and its marks, or a view-once item's words.
    public var body: some View {
        let padding = theme.components.mediaThumbnail.padding(in: theme)
        let events = MediaThumbnailEvents(log: log)
        let open = { MediaThumbnailLook.open(kind: kind, viewOnce: viewOnce, events: events, onOpen: onOpen) }
        if let viewOnce {
            MediaThumbnailViewOnce(kind: kind, viewOnce: viewOnce, timestamp: timestamp, time: time, open: open)
        } else {
            let pictureShape = LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)
            let reading = LoadedImageReading(picture, of: image, hasLoader: loader != nil)
            let accessibility = MediaThumbnailLook.accessibility(kind: kind, picture: reading, time: time)
            ZStack {
                Button(action: open) {
                    LoadedImage(image, preview: preview, failure: .placeholder, retries: retries)
                }
                .buttonStyle(MarkButtonStyle(focusShape: pictureShape))
                .hearsLoadedImage($picture)
                .viewAccessibility(accessibility) { (action: MediaThumbnailLook.Action) in
                    switch action {
                    case .open: open()
                    case .retry: LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
                    }
                }
                // The marks sit on the picture: a raised mark's shadow ends at its edge. VoiceOver hears them in the
                // picture's button.
                MediaThumbnailMarks(
                    kind: kind,
                    showsPlay: MediaThumbnailLook.showsPlay(kind: kind, transfer: transfer),
                    timestamp: timestamp,
                    padding: padding
                )
                .clipShape(pictureShape)
                .allowsHitTesting(false)
                .viewAccessibility(.hidden)
                // Always in place, though it draws nothing once the transfer is complete: it hears the transfer
                // complete, which it writes, and announces where a person acted on it.
                TransferOverlay(
                    transfer,
                    direction: direction,
                    onStart: onStartTransfer,
                    onCancel: onCancelTransfer,
                    onRetry: onRetryTransfer
                )
            }
        }
    }

    /// The time, status and flags at the item's corner.
    private var timestamp: TimestampLine? {
        MediaThumbnailLook.timestamp(date, status: status, flags: flags, viewOnce: viewOnce)
    }

    /// The time, status and flags as VoiceOver hears them, after the item's own words; none without a date.
    private var time: [Text] {
        date.map {
            TimestampLineLook.spokenWords($0, status: status, flags: flags, calendar: calendar, timeZone: timeZone)
        } ?? []
    }
}

/// The marks over a thumbnail's picture: a video's play mark in the middle once it's ready, its length at the bottom
/// leading corner, and the time at the trailing one; above each other at accessibility text sizes.
private struct MediaThumbnailMarks: View {
    let kind: GalleryItem.Kind
    let showsPlay: Bool
    let timestamp: TimestampLine?
    let padding: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.sideBySideLayout(alignment: .bottom, spacing: padding, stackedSpacing: padding)
        ZStack(alignment: .bottom) {
            if showsPlay {
                Icon(systemImage: "play.fill", coloring: .inherited, textStyle: .title2)
                    .padding(theme.spacing.medium)
                    .surface(.overlayOnMedia, in: Circle())
                    .viewAccessibility(.hidden)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            layout {
                length
                    .frame(maxWidth: .infinity, alignment: .leading)
                timestamp
            }
            .padding(padding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }

    /// A video's length, or, for a photo or a video without one, nothing that takes room.
    @ViewBuilder private var length: some View {
        if case .video(let length?) = kind {
            MediaThumbnailLength(length: length)
        } else {
            Color.clear
                .frame(width: 0, height: 0)
        }
    }
}

/// A video's length over its picture, on the theme's surface over media, as the time beside it is. VoiceOver hears it
/// in the thumbnail's value instead.
private struct MediaThumbnailLength: View {
    let length: Duration

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xxSmall) {
            Icon(systemImage: "video.fill", coloring: .inherited)
            DurationText(length)
        }
        .textLook(TextLook(.caption, coloring: .inherited))
        .padding(.horizontal, theme.spacing.xSmall)
        .padding(.vertical, theme.spacing.xxSmall)
        .surface(.overlayOnMedia, in: theme.corners.smallControl)
        .viewAccessibility(.hidden)
    }
}

/// A view-once item in its picture's place: a "1" and its kind before it's opened, a dashed circle and "Opened" after,
/// with the time, which VoiceOver hears in the item's words.
private struct MediaThumbnailViewOnce: View {
    let kind: GalleryItem.Kind
    let viewOnce: MediaThumbnail.ViewOnce
    let timestamp: TimestampLine?
    let time: [Text]
    let open: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let accessibility = MediaThumbnailLook.accessibility(kind: kind, viewOnce: viewOnce, time: time)
        let layout = theme.sideBySideLayout(
            alignment: .lastTextBaseline,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            if MediaThumbnailLook.isOpenable(viewOnce: viewOnce) {
                Button(action: open) {
                    MediaThumbnailViewOnceLabel(kind: kind, viewOnce: viewOnce)
                }
                .buttonStyle(MarkButtonStyle(focusShape: .roundedRectangle(radius: theme.corners.small)))
                .viewAccessibility(accessibility) { (_: MediaThumbnailLook.Action) in
                    open()
                }
            } else {
                MediaThumbnailViewOnceLabel(kind: kind, viewOnce: viewOnce)
                    .viewAccessibility(accessibility)
            }
            timestamp
                .viewAccessibility(.hidden)
        }
    }
}

/// A view-once item's mark and words.
private struct MediaThumbnailViewOnceLabel: View {
    let kind: GalleryItem.Kind
    let viewOnce: MediaThumbnail.ViewOnce

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            Icon(systemImage: MediaThumbnailLook.viewOnceSymbol(viewOnce), coloring: .inherited)
            Text(MediaThumbnailLook.shownWords(kind: kind, viewOnce: viewOnce))
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textMarkRoom(.vertical)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Media thumbnail") {
    ThemesPreview {
        HStack {
            MediaThumbnail(ImageReference(id: "photo"), kind: .video(length: .seconds(62))) {}
            MediaThumbnail(ImageReference(id: "photo"), transfer: .transferring(progress: 0.4)) {}
        }
        .frame(height: 160)
        MediaThumbnail(nil, viewOnce: .unopened, date: .now, status: .read) {}
        MediaThumbnail(nil, kind: .video(length: nil), viewOnce: .opened) {}
    }
}
