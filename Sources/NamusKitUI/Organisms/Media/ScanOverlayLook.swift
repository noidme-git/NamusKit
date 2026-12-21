import NamusKitCore
import SwiftUI

/// Where a scan overlay's frames go, what it dims, how its frames move, what VoiceOver hears and what a tap does.
enum ScanOverlayLook {
    /// Which frame it is, so a frame keeps its identity as it moves.
    enum Frame: Hashable {
        /// The frame where to aim, in the middle until something is found, then around the first thing found.
        case aim
        /// The frame around the thing found with this identifier, past the first.
        case found(String)
    }

    /// Where one frame sits.
    struct Placement: Identifiable, Equatable {
        /// Which frame it is.
        let id: Frame
        /// Where it sits, as a share of the overlay from its top-left corner; nil for where to aim, in the middle.
        let area: CGRect?
        /// Whether it's around the chosen thing, drawn heavier.
        let isChosen: Bool
    }

    /// What's dimmed.
    enum Dimming: Equatable {
        /// All but this area, in points: where to aim.
        case around(CGRect)
        /// The whole view.
        case whole
    }

    /// What VoiceOver does as the overlay appears or its phase changes.
    enum Cue: Equatable {
        /// Moves to the hint of this phase, which it reads: the app's words, which the kit can't speak for it. Each
        /// phase's hint is an element of its own, and the focus asked for names the phase, so a hint that changes
        /// under VoiceOver's focus is read again.
        case readHint(ScanOverlay.Phase)
        /// Announces how many things were found, and stays where it was.
        case announceFound(Int)
    }

    /// The phase shown for `phase`: found only where the app found something, else aiming.
    static func shown(_ phase: ScanOverlay.Phase, found: [ScanOverlay.Found]) -> ScanOverlay.Phase {
        phase == .found && found.isEmpty ? .aiming : phase
    }

    /// `area`, a share of the overlay from its top-left corner, in points in an overlay of `size`: the part of it
    /// inside the overlay, whichever corner its origin is at.
    static func area(_ area: CGRect, in size: CGSize) -> CGRect {
        let area = area.standardized
        func inside(_ share: CGFloat) -> CGFloat {
            min(max(share, 0), 1)
        }
        let left = inside(area.minX)
        let top = inside(area.minY)
        return CGRect(
            x: left * size.width,
            y: top * size.height,
            width: (inside(area.maxX) - left) * size.width,
            height: (inside(area.maxY) - top) * size.height
        )
    }

    /// The frames in `phase`: where to aim while aiming and once nothing was found; once found, that frame around the
    /// first thing `found`, so it moves there, and one around each other; none while the camera is unavailable. The
    /// one whose identifier is `chosen` is heavier.
    static func placements(phase: ScanOverlay.Phase, found: [ScanOverlay.Found], chosen: String?) -> [Placement] {
        switch shown(phase, found: found) {
        case .aiming, .notFound:
            [Placement(id: .aim, area: nil, isChosen: false)]
        case .unavailable:
            []
        case .found:
            found.enumerated().map { index, item in
                Placement(id: index == 0 ? .aim : .found(item.id), area: item.area, isChosen: item.id == chosen)
            }
        }
    }

    /// Where `placement` sits in an overlay of `size`, in points, where to aim as `metrics` say.
    static func frame(of placement: Placement, in size: CGSize, metrics: ScanOverlayMetrics) -> CGRect {
        placement.area.map { area($0, in: size) } ?? metrics.aimArea(in: size)
    }

    /// What's dimmed in `phase`, in an overlay of `size`: all but where to aim, as `metrics` say, while aiming and
    /// once nothing was found; the whole view while the camera is unavailable; nothing once something is found, so it
    /// shows clearly wherever it is.
    static func dimming(_ phase: ScanOverlay.Phase, in size: CGSize, metrics: ScanOverlayMetrics) -> Dimming? {
        switch phase {
        case .aiming, .notFound: .around(metrics.aimArea(in: size))
        case .unavailable: .whole
        case .found: nil
        }
    }

    /// How the frames move to what was found in `motion`: its quick motion, short; none where motion is reduced, so
    /// they jump there.
    static func frameMotion(_ motion: Theme.MotionStyle) -> Animation? {
        motion == .reduced ? nil : motion.animation(.quick)
    }

    /// What VoiceOver hears of the overlay: a container of the hint, the things found and Try Again.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the hint and Try Again: a group read before the things found, so a person who moves on
    /// from the hint reaches them; the hint keeps its words, and Try Again its own.
    static let panelAccessibility = ViewAccessibility(element: .container, sortPriority: 1)

    /// What VoiceOver hears of the dimming: nothing, since it's decoration.
    static let dimmingAccessibility = ViewAccessibility.hidden

    /// What VoiceOver hears of a thing found, at `index` among them: a button by the app's `name`, "Selected" while
    /// it's chosen; Voice Control answers to the name, and activating it chooses it.
    static func foundAccessibility(name: Text, isChosen: Bool, index: Int) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(name)),
            traits: isChosen ? .isSelected : [],
            activation: ViewAccessibility.ActionValue(index),
            inputLabels: [.given(name)],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What VoiceOver does as the phase shown goes from `old`, nil as the overlay appears, to `new`, with `count`
    /// things found: reads the hint as it appears; announces how many once something is found; moves to the new
    /// phase's hint as any other phase comes; nothing while the phase stays.
    static func cue(from old: ScanOverlay.Phase?, to new: ScanOverlay.Phase, count: Int) -> Cue? {
        guard let old else { return .readHint(new) }
        guard old != new else { return nil }
        return new == .found ? .announceFound(count) : .readHint(new)
    }

    /// "2 found": how many things the camera found, which VoiceOver announces.
    static func foundWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) found",
            bundle: #bundle,
            comment: """
                Announced by VoiceOver when the camera finds codes or things in its picture: how many, such as 2 \
                found. The one form is for a single one.
                """
        )
    }

    /// Announces "2 found" for `count` things found, in `locale`, through `announcer`.
    @MainActor
    static func announceFound(_ count: Int, locale: Locale, announcer: Announcer) {
        var words = foundWords(count)
        words.locale = locale
        announcer.announce(String(localized: words))
    }

    /// What a tap on `item`, at `index` among those found, does: chooses it, written to `events`; nothing where it's
    /// chosen already.
    static func choose(
        _ item: ScanOverlay.Found,
        at index: Int,
        selection: Binding<String?>,
        events: ScanOverlayEvents
    ) {
        guard selection.wrappedValue != item.id else { return }
        events.chosen(index: index)
        selection.wrappedValue = item.id
    }

    /// What Try Again does: writes the tap to `events`, then runs the app's `onRetry`.
    static func retry(events: ScanOverlayEvents, onRetry: () -> Void) {
        events.retryTapped()
        onRetry()
    }

    /// The hint's look: running text, in the colour of the surface it's on.
    static let hintText = TextLook(.body, coloring: .inherited)
}

/// How a scan overlay sizes where to aim, from its tokens in a theme.
struct ScanOverlayMetrics: Hashable {
    /// The side of the square where to aim, as a share of the overlay's shorter side.
    let aimShare: CGFloat

    /// A scan overlay's metrics with `tokens`: their share where it's above 0, at most 1; otherwise the standard one.
    init(_ tokens: ScanOverlayTokens) {
        aimShare = tokens.aimShare.flatMap { $0 > 0 && $0.isFinite ? min($0, 1) : nil } ?? Self.standardAimShare
    }

    /// The share where to aim when the tokens give none: three fifths of the shorter side.
    static let standardAimShare: CGFloat = 0.6

    /// Where to aim in an overlay of `size`, in points: a square in the middle, ``aimShare`` of the shorter side.
    func aimArea(in size: CGSize) -> CGRect {
        let side = min(size.width, size.height) * aimShare
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }
}

/// What a scan overlay writes to the log, under "ui.scan-overlay": the phase it shows, as it appears and as it
/// changes, a thing found chosen, by its place among those found, and Try Again. Never what was found, where, or its
/// name.
struct ScanOverlayEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.scan-overlay"

    /// Events written to `log`, under the scan overlay's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The overlay appeared, showing `phase`.
    func appeared(phase: ScanOverlay.Phase) {
        log.debug("appeared phase=\(name: phase)")
    }

    /// The phase it shows changed to `phase`.
    func phaseChanged(_ phase: ScanOverlay.Phase) {
        log.debug("phaseChanged phase=\(name: phase)")
    }

    /// A person chose the thing found at `index`.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }

    /// A person tapped Try Again.
    func retryTapped() {
        log.info("retryTapped")
    }
}
