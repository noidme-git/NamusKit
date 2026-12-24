import NamusKitCore
import SwiftUI

/// How far a zoomable image is magnified and moved: pure value code, which keeps the picture between fitting its frame
/// and the most magnification, and never lets its edges come inside the frame while it's magnified.
///
/// Points are measured from the frame's centre, where the picture sits, fitting it. A magnified picture moves only as
/// far as it reaches past the frame, so the bars beside a photo that doesn't fill its frame never show past its edges:
/// while it's still narrower or shorter than the frame, it stays in the middle that way.
struct ZoomGeometry: Hashable {
    /// How many times the picture is magnified: 1 where it fits its frame.
    var scale: CGFloat
    /// How far the picture's centre is from the frame's.
    var offset: CGSize

    /// The picture fitting its frame, in its middle.
    static let fit = ZoomGeometry(scale: 1, offset: .zero)

    /// How close two scales are and still count as one: a pinch never ends exactly on fitting.
    static let tolerance: CGFloat = 0.01

    /// Whether the picture is magnified past fitting its frame.
    var isZoomed: Bool {
        scale > 1 + Self.tolerance
    }

    /// The band the log writes for this zoom.
    var band: ZoomBand {
        ZoomBand(scale: scale)
    }

    /// This zoom magnified `factor` times around `anchor`, so the point of the picture under it stays there: kept
    /// between fitting and `maximum`, and to the picture's edges in `frame`. A factor that isn't a positive number
    /// changes nothing.
    func magnified(by factor: CGFloat, around anchor: CGPoint, in frame: ZoomFrame, maximum: CGFloat) -> ZoomGeometry {
        guard factor.isFinite, factor > 0 else { return self }
        let target = min(max(scale * factor, 1), max(maximum, 1))
        return zoomed(to: target, around: anchor, in: frame)
    }

    /// This zoom at `target` times around `anchor`, the point under it staying there, kept to the picture's edges in
    /// `frame`.
    func zoomed(to target: CGFloat, around anchor: CGPoint, in frame: ZoomFrame) -> ZoomGeometry {
        let ratio = target / max(scale, Self.tolerance)
        let moved = CGSize(
            width: anchor.x - (anchor.x - offset.width) * ratio,
            height: anchor.y - (anchor.y - offset.height) * ratio
        )
        return ZoomGeometry(scale: target, offset: moved).kept(in: frame)
    }

    /// This zoom moved by `delta`, kept to the picture's edges in `frame`.
    func panned(by delta: CGSize, in frame: ZoomFrame) -> ZoomGeometry {
        let moved = CGSize(width: offset.width + delta.width, height: offset.height + delta.height)
        return ZoomGeometry(scale: scale, offset: moved).kept(in: frame)
    }

    /// A fitting picture pulled down by `delta`'s height, as a swipe that closes it does: never above where it fits,
    /// nor sideways.
    func pulled(by delta: CGSize) -> ZoomGeometry {
        ZoomGeometry(scale: 1, offset: CGSize(width: 0, height: max(offset.height + delta.height, 0)))
    }

    /// A double tap at `anchor`: from fitting, `zoomedScale` times around it; magnified, fitting again.
    func toggled(at anchor: CGPoint, in frame: ZoomFrame, zoomedScale: CGFloat) -> ZoomGeometry {
        isZoomed ? .fit : Self.fit.zoomed(to: max(zoomedScale, 1), around: anchor, in: frame)
    }

    /// The next of `levels` up or down from this zoom, around the frame's centre; nil where there's none that way.
    func stepped(_ direction: StepDirection, through levels: [CGFloat], in frame: ZoomFrame) -> ZoomGeometry? {
        let sorted = levels.sorted()
        let next = direction == .increment
            ? sorted.first { $0 > scale + Self.tolerance }
            : sorted.last { $0 < scale - Self.tolerance }
        return next.map { zoomed(to: $0, around: .zero, in: frame) }
    }

    /// This zoom once its frame or its picture changes to `frame`, as on turning the phone, or once the picture is
    /// drawn: a magnified picture kept to its edges there, so no bar shows past them; a fitting one, or one pulled
    /// down to close, as it is.
    func refitted(to frame: ZoomFrame) -> ZoomGeometry {
        isZoomed ? kept(in: frame) : self
    }

    /// This zoom with its offset kept within how far the picture reaches past `frame` on each side.
    func kept(in frame: ZoomFrame) -> ZoomGeometry {
        let reach = frame.reach(at: scale)
        let kept = CGSize(
            width: min(max(offset.width, -reach.width), reach.width),
            height: min(max(offset.height, -reach.height), reach.height)
        )
        return ZoomGeometry(scale: scale, offset: kept)
    }
}

/// The frame a zoomable picture draws in, and the picture's size fitting it, unmagnified, in its middle: what a zoom
/// keeps the picture's edges to.
struct ZoomFrame: Hashable {
    /// The frame's size.
    let size: CGSize
    /// The picture's size fitting the frame: the frame's own until the picture is drawn, and never larger.
    let picture: CGSize

    /// The frame of `size`, its picture drawn `picture` big, fitting it; nil, or a size that isn't one, for a picture
    /// not drawn yet, taken to fill the frame.
    init(_ size: CGSize, picture: CGSize?) {
        self.size = size
        guard let picture, Self.isDrawn(picture) else {
            self.picture = size
            return
        }
        self.picture = CGSize(width: min(picture.width, size.width), height: min(picture.height, size.height))
    }

    /// How far the picture magnified `scale` times reaches past the frame on each side: nothing where it's still
    /// narrower or shorter than the frame.
    func reach(at scale: CGFloat) -> CGSize {
        CGSize(
            width: max((picture.width * scale - size.width) / 2, 0),
            height: max((picture.height * scale - size.height) / 2, 0)
        )
    }

    /// Whether `size` is one a picture is drawn at: finite, and more than nothing both ways.
    private static func isDrawn(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }
}

/// How far a zoomable image is magnified, as the log writes it: never the exact scale.
enum ZoomBand: Hashable, Sendable, CaseIterable {
    /// Fitting its frame.
    case fit
    /// Up to twice its size.
    case upToTwice
    /// Up to four times its size.
    case upToFourTimes
    /// More than four times its size.
    case beyondFourTimes

    /// The band of `scale`.
    init(scale: CGFloat) {
        switch scale {
        case ...(1 + ZoomGeometry.tolerance): self = .fit
        case ...(2 + ZoomGeometry.tolerance): self = .upToTwice
        case ...(4 + ZoomGeometry.tolerance): self = .upToFourTimes
        default: self = .beyondFourTimes
        }
    }
}

/// How a person zoomed or closed a picture.
enum ZoomSource: Hashable, Sendable, CaseIterable {
    /// Two fingers pinching.
    case pinch
    /// A double tap.
    case doubleTap
    /// VoiceOver's swipes and escape.
    case accessibility
    /// A key: plus, minus or Escape.
    case keyboard
    /// A swipe down.
    case swipe
}

/// A zoomable image's rules and what VoiceOver hears of it: pure value code, and the seam its swipe and VoiceOver's
/// escape call to close it.
enum ZoomableImageLook {
    /// What an accessibility action or a key asks of the image.
    enum Action: Hashable, Sendable {
        /// A swipe up or down, or plus or minus: the next magnification that way.
        case zoom(StepDirection)
        /// VoiceOver's escape, or the Escape key: close.
        case dismiss
        /// "Try Again", once the picture failed to load: load it again.
        case retry
    }

    /// How much of the picture must show in the scroll view it's in to count as in view: a hundredth, so it goes back
    /// to fitting only once it has all but gone, a few points at most at the edge of a page sliding away.
    static let inViewShare: CGFloat = 0.01

    /// Whether a picture `size` large shows at least ``inViewShare`` of itself in the scroll view it's in, whose
    /// bounds are `scrollBounds` in the picture's own space: always outside any scroll view (nil), and while it has no
    /// size yet.
    static func isInView(_ size: CGSize, within scrollBounds: CGRect?) -> Bool {
        let area = size.width * size.height
        guard let scrollBounds, area > 0 else { return true }
        let shown = CGRect(origin: .zero, size: size).intersection(scrollBounds)
        guard !shown.isNull else { return false }
        return shown.width * shown.height >= area * inViewShare
    }

    /// The magnification a double tap zooms to, where the most allows it: twice.
    static let doubleTapScale: CGFloat = 2

    /// The keys a keyboard zooms and closes the picture with: plus, and equals, which shares its key, minus, and
    /// Escape.
    static let keys: Set<KeyEquivalent> = ["+", "=", "-", .escape]

    /// What `key` asks of the picture: plus or equals a step in and minus a step out, as VoiceOver's swipes do, and
    /// Escape closing it where the app can close it (`canDismiss`); nil for a key it leaves to the views around it.
    static func action(for key: KeyEquivalent, canDismiss: Bool) -> Action? {
        switch key {
        case "+", "=": .zoom(.increment)
        case "-": .zoom(.decrement)
        case .escape: canDismiss ? .dismiss : nil
        default: nil
        }
    }

    /// Whether the picture takes drags: while it's zoomed, to move it, and where the app can close it (`canDismiss`),
    /// to pull it down. Else a drag has nothing to do here, and goes to the views around it, such as a viewer's pages.
    static func takesDrags(isZoomed: Bool, canDismiss: Bool) -> Bool {
        isZoomed || canDismiss
    }

    /// How many times its frame a picture is drawn at, for its load, where its zoom is in `band`, the band it settled
    /// in or a pinch began in: the top of the band, and never past `maximum`, so the loader is asked for a sharper
    /// picture once a zoom settles, and only where the band changed, never on each frame of a pinch.
    static func drawScale(in band: ZoomBand, maximum: CGFloat) -> CGFloat {
        let top: CGFloat = switch band {
        case .fit: 1
        case .upToTwice: 2
        case .upToFourTimes: 4
        case .beyondFourTimes: maximum
        }
        return min(top, max(maximum, 1))
    }

    /// The magnifications VoiceOver's swipes step through: fitting, twice, and the most.
    static func levels(maximum: CGFloat) -> [CGFloat] {
        let maximum = max(maximum, 1)
        return Array(Set([1, min(doubleTapScale, maximum), maximum])).sorted()
    }

    /// Whether a drag on a fitting picture pulls it down to close, by how it first moved, `translation`: only one that
    /// moves more up or down than sideways. A sideways one, such as a swipe to the next page that arcs down, never
    /// pulls, so it can't close a viewer, nor move the picture down and back as the page moves; the drag keeps what
    /// its first movement decided, as a swipe to reply keeps its own.
    static func pulls(firstMove translation: CGSize) -> Bool {
        abs(translation.height) > abs(translation.width)
    }

    /// Whether a fitting picture pulled down `distance` points, heading for `predicted` once let go, closes in a frame
    /// `height` points tall: past a fifth of its height, or flicked past two fifths.
    static func dismisses(distance: CGFloat, predicted: CGFloat, height: CGFloat) -> Bool {
        guard height > 0 else { return false }
        return distance > height / 5 || predicted > height * 2 / 5
    }

    /// What VoiceOver hears of the picture at `zoom`, showing as `picture` reads it: one element, an image, named by
    /// the picture's label, or "Photo" where the app gave none, then why it doesn't show yet, "Loading", "Couldn't
    /// load" or "Hidden"; how far it's magnified as a percentage, "200%", for its value; adjustable, a swipe up or
    /// down zooming in or out a step; "Try Again" among its actions once the picture failed to load; and, where the
    /// app can close it (`canDismiss`), VoiceOver's escape closing it.
    static func accessibility(zoom: ZoomGeometry, canDismiss: Bool, picture: LoadedImageReading) -> ViewAccessibility {
        let photo = Text(ContentKind.photoWords)
        let words = picture.label == nil ? [photo] + picture.words : picture.words
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(SpokenList.joined(words) ?? photo)),
            value: .formatted(Double(zoom.scale), format: percent),
            traits: .isImage,
            actions: picture.actions(retry: Action.retry),
            adjustment: ViewAccessibility.Adjustment(
                increment: Action.zoom(.increment),
                decrement: Action.zoom(.decrement)
            ),
            escape: canDismiss ? ViewAccessibility.ActionValue(Action.dismiss) : nil
        )
    }

    /// What closing does: writes how a person closed it, then `onDismiss` runs.
    static func dismiss(_ source: ZoomSource, events: ZoomableImageEvents, onDismiss: () -> Void) {
        events.dismissed(source)
        onDismiss()
    }

    /// How a magnification reads: a whole percentage, "200%".
    private static let percent = FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(0))
}

/// What a zoomable image writes to the log, under "ui.zoomable-image": that it showed and how it closed, the zooms
/// people make, by band, and a zoom put back to fitting once it had gone from view. Never the picture or its exact
/// magnification.
struct ZoomableImageEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.zoomable-image"

    /// Events written to `log`, under the zoomable image's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The picture showed.
    func shown() {
        log.notice("shown")
    }

    /// The picture went back to fitting from a zoom, or from a pull down, once it had gone from view.
    func fittedOutOfView() {
        log.debug("fitted reason=leftView")
    }

    /// A person closed it, by `source`.
    func dismissed(_ source: ZoomSource) {
        log.notice("dismissed source=\(name: source)")
    }

    /// A zoom a person made by `source`, which began in `before`, ended at `zoom`: a pinch writes the band it settled
    /// in at debug, and any zoom its band at info where the band changed.
    func ended(_ source: ZoomSource, from before: ZoomBand, at zoom: ZoomGeometry) {
        if source == .pinch {
            log.debug("scale band=\(name: zoom.band)")
        }
        if zoom.band != before {
            log.info("zoomed band=\(name: zoom.band) source=\(name: source)")
        }
    }
}
