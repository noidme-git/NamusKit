import NamusKitCore
import SwiftUI

/// A photo people zoom into and move around, full screen or in a viewer's page, and swipe down to close.
///
/// It fills the frame it's given with a ``LoadedImage`` fitting inside it, unclipped, and the app's ``ImageLoader``
/// loads it as every image in the kit loads.
///
/// ```swift
/// ZoomableImage(photo.reference, preview: photo.preview) {
///     isViewerShown = false
/// }
/// .ignoresSafeArea()
/// ```
///
/// - States: fitting its frame; zoomed, up to four times its size unless ``ZoomableImageTokens`` say otherwise; and
///   moving, while a finger pans it or pulls it down.
/// - Interactions: a pinch zooms around the fingers, between fitting and the most; a double tap zooms to twice the size
///   around the tap, or back to fitting; a drag moves a zoomed picture, never past its edges. Fitting, a drag down
///   pulls the picture with the finger, and, where the app gives `onDismiss`, letting go past a fifth of the height, or
///   flicking past two fifths, closes it; a shorter pull settles back. The double tap and the settling move in the
///   theme's motion, which Reduce Motion makes a short ease; the pinch, the pan and the pull follow the finger.
///
/// VoiceOver reads the picture as its image reads, with how far it's zoomed as its value, "100%", and it's adjustable:
/// a swipe up zooms in a step, from fitting to twice to the most, and a swipe down zooms out. Where the app gives
/// `onDismiss`, VoiceOver's escape, a two-finger scrub, closes it.
///
/// It writes to the log under "ui.zoomable-image": at notice, that it showed and how a person closed it, a swipe or
/// VoiceOver's escape; at info, a zoom a person made that changed its band (fitting, up to twice, up to four times, or
/// more), and how, a pinch, a double tap or VoiceOver; at debug, the band each pinch settled in. Its image writes its
/// own loads. Never the picture or its exact magnification.
///
/// Don't use it for a thumbnail in a list or a conversation: that's ``MediaThumbnail``, which opens the viewer this
/// sits in.
///
/// - Made of: a ``LoadedImage``, with a pinch, a double tap and a drag.
/// - Used by: ``MediaViewer``'s photos, and an app's photo viewers.
public struct ZoomableImage: View {
    private let reference: ImageReference?
    private let preview: ImageReference?
    private let onDismiss: (() -> Void)?

    /// Creates a zoomable image.
    ///
    /// - Parameters:
    ///   - reference: The image to load; nil for one the person may not see yet, which shows a lock.
    ///   - preview: A small image the sender made, shown blurred while the full image loads; none by default.
    ///   - onDismiss: Closes it, once a person swipes it down or VoiceOver's escape asks; nil where it doesn't close,
    ///     as in a page of a viewer that closes some other way.
    public init(_ reference: ImageReference?, preview: ImageReference? = nil, onDismiss: (() -> Void)? = nil) {
        self.reference = reference
        self.preview = preview
        self.onDismiss = onDismiss
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var zoom = ZoomGeometry.fit
    /// The pinch in progress: its last magnification and the band it began in; nil between pinches.
    @State private var pinch: ZoomGesture?
    /// The drag in progress: its last translation and the band it began in; nil between drags.
    @State private var drag: ZoomGesture?
    /// The size the picture is drawn at, fitting the frame, as its image tells once it shows: what a zoom keeps to.
    @State private var pictureSize: CGSize?
    /// Whether a pinch is in progress: it turns false whenever one ends, also where the system cancelled it.
    @GestureState private var isPinching = false
    /// Whether a drag is in progress: it turns false whenever one ends, also where the system cancelled it.
    @GestureState private var isDragging = false

    /// The picture.
    public var body: some View {
        let maximum = theme.components.zoomableImage.resolvedMaximumScale
        GeometryReader { proxy in
            let size = proxy.size
            LoadedImage(reference, preview: preview, contentMode: .fit)
                .componentTokens(\.loadedImage, LoadedImageTokens(isClipped: false))
                .frame(width: size.width, height: size.height)
                .scaleEffect(zoom.scale)
                .offset(zoom.offset)
                .frame(width: size.width, height: size.height)
                .contentShape(.rect)
                .gesture(
                    SpatialTapGesture(count: 2).onEnded { tap in
                        doubleTap(at: Self.anchor(tap.location, in: size), in: size, maximum: maximum)
                    }
                )
                .simultaneousGesture(pinchGesture(in: size, maximum: maximum))
                .simultaneousGesture(dragGesture(in: size))
                .viewAccessibility(
                    ZoomableImageLook.accessibility(zoom: zoom, canDismiss: onDismiss != nil)
                ) { (action: ZoomableImageLook.Action) in
                    perform(action, in: size, maximum: maximum)
                }
        }
        .clipped()
        .preference(key: ZoomedKey.self, value: zoom.isZoomed)
        .onAppear {
            ZoomableImageEvents(log: log).shown()
        }
        .onChange(of: isPinching) { _, isPinching in
            // A pinch the system cancelled ends without `onEnded`: it ends here, so the next one starts afresh.
            if !isPinching { endPinch() }
        }
        .onChange(of: isDragging) { _, isDragging in
            if !isDragging { endDrag(predicted: .zero, height: 0) }
        }
        .onPreferenceChange(LoadedPictureSizeKey.self) { pictureSize = $0 }
    }

    /// The pinch: zooms around where the fingers went down, by how far they've spread since the last change.
    private func pinchGesture(in size: CGSize, maximum: CGFloat) -> some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, isPinching, _ in isPinching = true }
            .onChanged { value in
                var progress = pinch ?? ZoomGesture(band: zoom.band)
                let factor = value.magnification / progress.lastMagnification
                progress.lastMagnification = value.magnification
                pinch = progress
                zoom = zoom.magnified(
                    by: factor,
                    around: Self.anchor(value.startLocation, in: size),
                    in: ZoomFrame(size, picture: pictureSize),
                    maximum: maximum
                )
            }
            .onEnded { _ in endPinch() }
    }

    /// The drag: pans a zoomed picture, or pulls a fitting one down where it can close; still while a pinch zooms.
    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture()
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { value in
                var progress = drag ?? ZoomGesture(band: zoom.band)
                let delta = CGSize(
                    width: value.translation.width - progress.lastTranslation.width,
                    height: value.translation.height - progress.lastTranslation.height
                )
                progress.lastTranslation = value.translation
                drag = progress
                guard pinch == nil else { return }
                if zoom.isZoomed {
                    zoom = zoom.panned(by: delta, in: ZoomFrame(size, picture: pictureSize))
                } else if onDismiss != nil {
                    zoom = zoom.pulled(by: delta)
                }
            }
            .onEnded { value in
                endDrag(predicted: value.predictedEndTranslation, height: size.height)
            }
    }

    /// Ends the pinch in progress, if there is one: back to fitting where it ended there, and written.
    private func endPinch() {
        guard let ended = pinch else { return }
        pinch = nil
        if !zoom.isZoomed, zoom != .fit {
            withAnimation(theme.motion.animation(.quick)) { zoom = .fit }
        }
        ZoomableImageEvents(log: log).ended(.pinch, from: ended.band, at: zoom)
    }

    /// Ends the drag in progress, if there is one: a pull down far enough, or heading `predicted` far enough in a frame
    /// `height` tall, closes the picture; a shorter one settles back.
    private func endDrag(predicted: CGSize, height: CGFloat) {
        guard drag != nil else { return }
        drag = nil
        guard !zoom.isZoomed, zoom.offset != .zero else { return }
        if let onDismiss, ZoomableImageLook.dismisses(
            distance: zoom.offset.height,
            predicted: predicted.height,
            height: height
        ) {
            ZoomableImageLook.dismiss(.swipe, events: ZoomableImageEvents(log: log), onDismiss: onDismiss)
        } else {
            withAnimation(theme.motion.animation(.quick)) { zoom = .fit }
        }
    }

    /// Zooms to twice the size around `anchor`, or back to fitting, in the theme's motion.
    private func doubleTap(at anchor: CGPoint, in size: CGSize, maximum: CGFloat) {
        let before = zoom.band
        let zoomedScale = min(ZoomableImageLook.doubleTapScale, maximum)
        withAnimation(theme.motion.animation(.standard)) {
            zoom = zoom.toggled(at: anchor, in: ZoomFrame(size, picture: pictureSize), zoomedScale: zoomedScale)
        }
        ZoomableImageEvents(log: log).ended(.doubleTap, from: before, at: zoom)
    }

    /// Runs an accessibility action: a step of zoom around the centre, or closing.
    private func perform(_ action: ZoomableImageLook.Action, in size: CGSize, maximum: CGFloat) {
        switch action {
        case .zoom(let direction):
            let levels = ZoomableImageLook.levels(maximum: maximum)
            guard let next = zoom.stepped(direction, through: levels, in: ZoomFrame(size, picture: pictureSize)) else {
                return
            }
            let before = zoom.band
            withAnimation(theme.motion.animation(.standard)) { zoom = next }
            ZoomableImageEvents(log: log).ended(.accessibility, from: before, at: next)
        case .dismiss:
            guard let onDismiss else { return }
            ZoomableImageLook.dismiss(.accessibility, events: ZoomableImageEvents(log: log), onDismiss: onDismiss)
        }
    }

    /// `location` in the frame of `size` as a point from its centre, where the zoom's sums measure from.
    private static func anchor(_ location: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: location.x - size.width / 2, y: location.y - size.height / 2)
    }
}

/// Whether a zoomable image is zoomed, as it tells the views around it: true while any one below is.
struct ZoomedKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension View {
    /// Runs `action` with whether a ``ZoomableImage`` in this view is zoomed, each time that changes: so a viewer that
    /// pages through photos stops paging while one is zoomed, and a drag moves the photo instead.
    ///
    /// ```swift
    /// Carousel("Photos", photos, selection: $shown) { photo in
    ///     ZoomableImage(photo.reference)
    /// }
    /// .onZoomChange { isZoomed = $0 }
    /// .scrollDisabled(isZoomed)
    /// ```
    ///
    /// - Made of: the zoom each ``ZoomableImage`` below tells the views around it, as a preference.
    /// - Used by: an app's photo viewers that page.
    public func onZoomChange(_ action: @escaping (_ isZoomed: Bool) -> Void) -> some View {
        onPreferenceChange(ZoomedKey.self, perform: action)
    }
}

/// A pinch or a drag in progress on a zoomable image: what it last moved by, so each change moves the picture by the
/// difference, and the band the zoom was in when it began, for the log.
private struct ZoomGesture: Equatable {
    var lastMagnification: CGFloat = 1
    var lastTranslation: CGSize = .zero
    let band: ZoomBand

    init(band: ZoomBand) {
        self.band = band
    }
}

#Preview("Zoomable image") {
    ThemesPreview {
        ZoomableImage(ImageReference(id: "photo")) {}
            .frame(width: 280, height: 360)
    }
}
