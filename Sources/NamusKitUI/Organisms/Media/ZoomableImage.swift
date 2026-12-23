import NamusKitCore
import SwiftUI

/// A photo people zoom into and move around, full screen or in a viewer's page, and swipe down to close.
///
/// It fills the frame it's given with a ``LoadedImage`` fitting inside it, clipped only by its frame, and the app's
/// ``ImageLoader`` loads it as every image in the kit loads. It asks the loader for the pixels it draws: its frame's
/// while it fits, and, once a zoom settles in a band, as many more as the top of the band, up to the most it zooms, so
/// a zoomed photo shows its detail; the picture showing stays while the sharper one loads.
///
/// ```swift
/// ZoomableImage(photo.reference, preview: photo.preview) {
///     isViewerShown = false
/// }
/// .ignoresSafeArea()
/// ```
///
/// In a ``Carousel``'s pages, a photo zoomed in stops the paging while its page is in view, so a drag moves the photo.
/// Once the carousel comes to rest on another page, the photo is back at fitting, without motion as it's off screen,
/// so a person who comes back to it finds it whole.
///
/// ```swift
/// Carousel("Photos", photos, selection: $shown) { photo in
///     ZoomableImage(photo.reference)
/// }
/// ```
///
/// - States: fitting its frame; zoomed, up to four times its size unless ``ZoomableImageTokens`` say otherwise; and
///   moving, while a finger pans it or pulls it down.
/// - Interactions: a pinch zooms around the fingers, between fitting and the most; a double tap zooms to twice the size
///   around the tap, or back to fitting; a drag moves a zoomed picture, never past its edges, and a zoomed picture
///   whose frame changes, as on turning the phone, or whose picture is drawn, is kept to its edges there at once,
///   without motion. Fitting, where the app gives `onDismiss`, a drag down pulls the picture with the finger, and
///   letting go past a fifth of the height, or flicking past two fifths, closes it; a shorter pull settles back. A drag
///   that starts more sideways than down, as a swipe to the next page does, never pulls, however it curves after.
///   Fitting, without `onDismiss`, it leaves drags to the views around it, such as a viewer's pages. Under a keyboard,
///   plus zooms in a step and minus out, as VoiceOver's swipes do, and Escape closes it where the app gives
///   `onDismiss`. The double tap, the steps and the settling move in the theme's motion, which Reduce Motion makes a
///   short ease; the pinch, the pan and the pull follow the finger.
///
/// VoiceOver reads the picture as one image, by its reference's label, or "Photo" where it has none, then why it
/// doesn't show yet, "Loading", "Couldn't load" or "Hidden", with how far it's zoomed as its value, "100%", and it's
/// adjustable: a swipe up zooms in a step, from fitting to twice to the most, and a swipe down zooms out. Once the
/// picture failed to load, "Try Again" is one of its actions. Where the app gives `onDismiss`, VoiceOver's escape, a
/// two-finger scrub, closes it. It takes keyboard focus, and shows the theme's focus ring while it has it.
///
/// It writes to the log under "ui.zoomable-image": at notice, that it showed and how a person closed it, a swipe,
/// VoiceOver's escape or the Escape key; at info, a zoom a person made that changed its band (fitting, up to twice, up
/// to four times, or more), and how, a pinch, a double tap, VoiceOver or a key; at debug, the band each pinch settled
/// in, and a zoom put back to fitting once its page left view. Its image writes its own loads, and a person asking to
/// try again. Never the picture or its exact magnification.
///
/// Don't use it for a thumbnail in a list or a conversation: that's ``MediaThumbnail``, which opens the viewer this
/// sits in.
///
/// - Made of: a ``LoadedImage``, with a pinch, a double tap, a drag, its keys and the theme's focus ring.
/// - Used by: ``MediaViewer``'s photos, and an app's photo viewers, such as a ``Carousel`` of them.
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
    @Environment(\.imageLoader) private var loader
    /// Whether its page is in view, as the pager it's on tells: once it isn't, the picture goes back to fitting.
    @Environment(\.isPageInView) private var isPageInView
    @EnvironmentLog private var log
    @State private var zoom = ZoomGeometry.fit
    /// Where the picture's load is, as the picture reports it.
    @State private var picture = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the picture again.
    @State private var retries = 0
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
    /// Whether it has keyboard focus, so its keys zoom and close it.
    @FocusState private var isFocused: Bool

    /// The picture.
    public var body: some View {
        let maximum = theme.components.zoomableImage.resolvedMaximumScale
        let canDismiss = onDismiss != nil
        let reading = LoadedImageReading(picture, of: reference, hasLoader: loader != nil)
        // The scale the zoom settled at, or a pinch began at, so a pinch in progress starts no load.
        let drawScale = ZoomableImageLook.drawScale(in: pinch?.band ?? zoom.band, maximum: maximum)
        GeometryReader { proxy in
            let size = proxy.size
            LoadedImage(
                reference,
                preview: preview,
                contentMode: .fit,
                failure: .retry,
                retries: retries,
                clip: .frame,
                drawScale: drawScale,
                measuresPicture: true
            )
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
                .simultaneousGesture(
                    dragGesture(in: size),
                    isEnabled: ZoomableImageLook.takesDrags(isZoomed: zoom.isZoomed, canDismiss: canDismiss)
                )
                .focusable()
                .focused($isFocused)
                .focusRing(isFocused: isFocused, in: Rectangle())
                .onKeyPress(keys: ZoomableImageLook.keys) { press in
                    guard let action = ZoomableImageLook.action(for: press.key, canDismiss: canDismiss) else {
                        return .ignored
                    }
                    perform(action, source: .keyboard, in: size, maximum: maximum)
                    return .handled
                }
                .viewAccessibility(
                    ZoomableImageLook.accessibility(zoom: zoom, canDismiss: canDismiss, picture: reading)
                ) { (action: ZoomableImageLook.Action) in
                    perform(action, source: .accessibility, in: size, maximum: maximum)
                }
                .onChange(of: ZoomFrame(size, picture: pictureSize)) { _, frame in
                    zoom = zoom.refitted(to: frame)
                }
        }
        .clipped()
        .hearsLoadedImage($picture)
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
        .onChange(of: isPageInView) { _, isInView in
            if !isInView { fitOutOfView() }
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
                var progress = drag ?? ZoomGesture(
                    band: zoom.band,
                    pulls: ZoomableImageLook.pulls(firstMove: value.translation)
                )
                let delta = CGSize(
                    width: value.translation.width - progress.lastTranslation.width,
                    height: value.translation.height - progress.lastTranslation.height
                )
                progress.lastTranslation = value.translation
                drag = progress
                guard pinch == nil else { return }
                if zoom.isZoomed {
                    zoom = zoom.panned(by: delta, in: ZoomFrame(size, picture: pictureSize))
                } else if onDismiss != nil, progress.pulls {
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

    /// Puts the picture back to fitting once its page left view, without motion, as it's off screen: so a person who
    /// comes back to it finds it whole. Written where it was zoomed or pulled; a fitting one has nothing to put back.
    private func fitOutOfView() {
        guard zoom != .fit else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { zoom = .fit }
        ZoomableImageEvents(log: log).fittedOutOfView()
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

    /// Runs what VoiceOver or a key, as `source` says, asks: a step of zoom around the centre, closing, or loading the
    /// picture again.
    private func perform(_ action: ZoomableImageLook.Action, source: ZoomSource, in size: CGSize, maximum: CGFloat) {
        switch action {
        case .zoom(let direction):
            let levels = ZoomableImageLook.levels(maximum: maximum)
            guard let next = zoom.stepped(direction, through: levels, in: ZoomFrame(size, picture: pictureSize)) else {
                return
            }
            let before = zoom.band
            withAnimation(theme.motion.animation(.standard)) { zoom = next }
            ZoomableImageEvents(log: log).ended(source, from: before, at: next)
        case .dismiss:
            guard let onDismiss else { return }
            ZoomableImageLook.dismiss(source, events: ZoomableImageEvents(log: log), onDismiss: onDismiss)
        case .retry:
            LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
        }
    }

    /// `location` in the frame of `size` as a point from its centre, where the zoom's sums measure from.
    private static func anchor(_ location: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: location.x - size.width / 2, y: location.y - size.height / 2)
    }
}

/// Whether a zoomable image is zoomed, as it tells the views around it: true while any one below is. A ``Carousel``
/// passes on only its page in view's, and stops its paging while that one is zoomed.
struct ZoomedKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension EnvironmentValues {
    /// Whether the page a view is on is in view, as the pager it's on tells its pages, such as a ``Carousel``: true
    /// outside any pager. A ``ZoomableImage`` whose page leaves view goes back to fitting, so a person who comes back
    /// finds the photo whole.
    @Entry var isPageInView = true
}

/// A pinch or a drag in progress on a zoomable image: what it last moved by, so each change moves the picture by the
/// difference; the band the zoom was in when it began, for the log; and, for a drag, whether it pulls a fitting
/// picture down, as its first movement decided.
private struct ZoomGesture: Equatable {
    var lastMagnification: CGFloat = 1
    var lastTranslation: CGSize = .zero
    let band: ZoomBand
    let pulls: Bool

    init(band: ZoomBand, pulls: Bool = false) {
        self.band = band
        self.pulls = pulls
    }
}

#Preview("Zoomable image") {
    ThemesPreview {
        ZoomableImage(ImageReference(id: "photo")) {}
            .frame(width: 280, height: 360)
    }
}
