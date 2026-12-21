import NamusKitCore
import SwiftUI

/// What lies over the app's camera view while it looks for a code or for things in the picture: where to aim, frames
/// around what the app found, the one a person chose, the app's hint, and Try Again once nothing was found.
///
/// The camera and what finds things in its picture are the app's. The app lays the overlay over its camera view, at
/// the same size, and passes the phase the scan is at, what it found, each as an area of the view with a name, which
/// one is chosen, and a hint in its own words for the phase, such as "Point at a code" while aiming, or "No code found.
/// Hold steady." once nothing was found.
///
/// While aiming, a ``ViewfinderFrame`` shows where to point: a square in the middle, by default three fifths as wide
/// as the view's shorter side, as ``ScanOverlayTokens`` set, with the view around it dimmed as the theme dims what's
/// behind words over a photo. Once
/// something is found, that frame moves to the first thing found, each other thing found gets a frame of its own, and
/// nothing is dimmed; the chosen one's frame is heavier. Once nothing was found, the frame shows where to aim again,
/// with Try Again under the hint where the app gives it. While the camera can't be used, the whole view is dimmed under
/// the hint. The hint sits at the bottom, centred, on the surface the theme gives what lies over photos and video; it
/// wraps, and scrolls where it doesn't fit.
///
/// ```swift
/// ScanOverlay(
///     phase: scanner.phase,
///     found: scanner.codes.map { code in
///         ScanOverlay.Found(id: code.id, area: code.area, name: Text(code.kindName))
///     },
///     selection: $chosenCode,
///     hint: Text(scanner.hint),
///     onRetry: { scanner.start() }
/// )
/// ```
///
/// Two things are the app's to do. Keep `found` steady while what it found drops out of the picture for a frame or
/// two, as detection does, by smoothing its own detection: each turn back to found announces it again and each turn
/// away moves VoiceOver to the hint. And once it has acted on a choice, such as opening the code chosen, set the
/// selection back to nil: a tap on the thing already chosen changes nothing, so the same code can be chosen again only
/// once nothing is.
///
/// - States: aiming; found, one thing or several; one chosen; nothing found; the camera unavailable.
/// - Interactions: a tap on a found thing chooses it; Try Again once nothing was found.
///
/// The frames move to what was found in the theme's quick motion, and jump there with Reduce Motion. As the overlay
/// appears, and each time its phase changes, VoiceOver moves to the hint, since it's the app's words, which the kit
/// can't speak for it: each phase's hint is an element of its own, so it's read even where VoiceOver was already on
/// the last one. Once something is found, VoiceOver announces how many instead, such as "2 found", once. The
/// hint and Try Again are read first; then each thing found, a button read by the app's name, Selected while it's
/// chosen, taking taps over at least the minimum area; the frames and the dimming are skipped. Areas are where things
/// are in the picture, so they don't mirror in right-to-left languages; the hint and Try Again follow the language,
/// and grow with Dynamic Type.
///
/// It writes to the log under "ui.scan-overlay": at debug its phase as it appears and each time the phase it shows
/// changes; at info a thing found chosen, by its place among those found, and Try Again. Never what was found, where,
/// or its name.
///
/// Don't use it for the camera's own controls, such as its shutter: they sit beside it, outside the camera's picture.
///
/// - Made of: ``ViewfinderFrame``s, a dimming as dark as a legibility scrim, a button over each thing found, the app's
///   hint in the body text look on the overlay-on-media `surface(_:in:isSelected:isFocused:isInvalid:isInteractive:)`,
///   and Try Again in the ``FloatingButtonStyle`` over media; the aim frame's size from ``ScanOverlayTokens``.
/// - Used by: an app's camera views, where it scans a code or finds things to choose.
public struct ScanOverlay: View {
    /// What a scan is at.
    public enum Phase: Hashable, Sendable, CaseIterable {
        /// Looking: a frame in the middle shows where to point.
        case aiming
        /// Something was found: a frame around each thing found.
        case found
        /// Nothing was found, as the app decides, such as after a while: the frame where to aim, and Try Again where
        /// the app gives it.
        case notFound
        /// The camera can't be used, such as without permission: the whole view dimmed under the app's hint.
        case unavailable
    }

    /// Something the app found in the camera's picture: what the app knows it by, where it is, and its name. It's
    /// `Sendable`, so the app's detection may make it on another actor and hand it to the view's.
    public struct Found: Identifiable, Sendable, Equatable {
        /// What the app knows it by: the selection holds it once it's chosen.
        public let id: String
        /// Where it is, as a share of the overlay's width and height from its top-left corner, each from 0 to 1, such
        /// as its box in the camera view divided by the view's size. A box measured up from the bottom-left corner is
        /// turned over first, its top at `1 - maxY`. It isn't mirrored in right-to-left languages, as the picture
        /// isn't, and what reaches past the overlay's edges is cut at them.
        public var area: CGRect
        /// What VoiceOver reads it as, such as "QR code" or "Lamp".
        public var name: Text

        /// Creates something found.
        ///
        /// - Parameters:
        ///   - id: What the app knows it by.
        ///   - area: Where it is, as a share of the overlay from its top-left corner.
        ///   - name: What VoiceOver reads it as.
        public init(id: String, area: CGRect, name: Text) {
            self.id = id
            self.area = area
            self.name = name
        }
    }

    private let phase: Phase
    private let found: [Found]
    private let selection: Binding<String?>
    private let hint: Text
    private let onRetry: (() -> Void)?

    /// Creates the overlay.
    ///
    /// - Parameters:
    ///   - phase: What the scan is at.
    ///   - found: What the app found, shown in the found phase; with nothing in it, the overlay shows where to aim.
    ///   - selection: The identifier of the thing found that's chosen, or nil for none: set it back to nil once the
    ///     app has acted on the choice, so the same thing can be chosen again.
    ///   - hint: What to do, in the app's words for the phase, such as "Point at a code".
    ///   - onRetry: What Try Again does once nothing was found, such as looking again; nil, the default, for no Try
    ///     Again.
    public init(
        phase: Phase,
        found: [Found] = [],
        selection: Binding<String?>,
        hint: Text,
        onRetry: (() -> Void)? = nil
    ) {
        self.phase = phase
        self.found = found
        self.selection = selection
        self.hint = hint
        self.onRetry = onRetry
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.announcer) private var announcer
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    /// The phase whose hint VoiceOver is asked to read: a new phase is a new value, so it's asked again.
    @AccessibilityFocusState private var readingHint: Phase?

    /// The overlay.
    public var body: some View {
        let events = ScanOverlayEvents(log: log)
        let shown = ScanOverlayLook.shown(phase, found: found)
        let metrics = ScanOverlayMetrics(theme.components.scanOverlay)
        ZStack(alignment: .bottom) {
            GeometryReader { proxy in
                marks(shown, in: proxy.size, metrics: metrics, events: events)
            }
            // Where things are in the picture, which doesn't mirror.
            .environment(\.layoutDirection, .leftToRight)
            ViewThatFits(in: .vertical) {
                panel(shown, events: events)
                ScrollView {
                    panel(shown, events: events)
                }
            }
        }
        .viewAccessibility(ScanOverlayLook.accessibility)
        .onAppear {
            events.appeared(phase: shown)
            perform(ScanOverlayLook.cue(from: nil, to: shown, count: found.count))
        }
        .onChange(of: shown) { old, new in
            events.phaseChanged(new)
            perform(ScanOverlayLook.cue(from: old, to: new, count: found.count))
        }
    }

    /// The dimming, the frames and the buttons over what was found, in `phase`, laid out in `size` as `metrics` say.
    private func marks(
        _ phase: Phase,
        in size: CGSize,
        metrics: ScanOverlayMetrics,
        events: ScanOverlayEvents
    ) -> some View {
        let placements = ScanOverlayLook.placements(phase: phase, found: found, chosen: selection.wrappedValue)
        return ZStack(alignment: .topLeading) {
            if let dimming = ScanOverlayLook.dimming(phase, in: size, metrics: metrics) {
                ScanDimming(dimming: dimming, radius: theme.corners.large)
                    .fill(Color.black.opacity(LegibilityScrimLook.opacity(in: theme)), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                    .viewAccessibility(ScanOverlayLook.dimmingAccessibility)
            }
            ZStack(alignment: .topLeading) {
                ForEach(placements) { placement in
                    let frame = ScanOverlayLook.frame(of: placement, in: size, metrics: metrics)
                    ViewfinderFrame(isChosen: placement.isChosen)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
            .animation(ScanOverlayLook.frameMotion(theme.motion), value: placements)
            if phase == .found {
                ForEach(Array(found.enumerated()), id: \.element.id) { index, item in
                    foundButton(item, at: index, in: size, events: events)
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// The button over `item`, at `index` among those found, that chooses it.
    private func foundButton(_ item: Found, at index: Int, in size: CGSize, events: ScanOverlayEvents) -> some View {
        let area = ScanOverlayLook.area(item.area, in: size)
        let accessibility = ScanOverlayLook.foundAccessibility(
            name: item.name,
            isChosen: item.id == selection.wrappedValue,
            index: index
        )
        return Button {
            ScanOverlayLook.choose(item, at: index, selection: selection, events: events)
        } label: {
            Color.clear
        }
        .buttonStyle(MarkButtonStyle(focusShape: .roundedRectangle(radius: theme.corners.large)))
        .frame(width: area.width, height: area.height)
        .viewAccessibility(accessibility) { (_: Int) in
            ScanOverlayLook.choose(item, at: index, selection: selection, events: events)
        }
        .position(x: area.midX, y: area.midY)
    }

    /// The hint, and Try Again under it once nothing was found, across the bottom.
    private func panel(_ phase: Phase, events: ScanOverlayEvents) -> some View {
        VStack(spacing: theme.spacing.small) {
            hint
                .textLook(ScanOverlayLook.hintText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, theme.spacing.medium)
                .padding(.vertical, theme.spacing.small)
                .surface(.overlayOnMedia, in: SurfaceShape.roundedRectangle(radius: theme.corners.medium))
                .accessibilityFocused($readingHint, equals: phase)
                // Each phase's hint is an element of its own, which the focus asked for names: VoiceOver doesn't read
                // again an element it's on whose words change, nor move to one it's on.
                .id(phase)
            if phase == .notFound, let onRetry {
                Button {
                    ScanOverlayLook.retry(events: events, onRetry: onRetry)
                } label: {
                    Text(KitWords.tryAgain)
                }
                .buttonStyle(.floating(over: .media))
            }
        }
        .padding(theme.spacing.large)
        .frame(maxWidth: .infinity)
        .viewAccessibility(ScanOverlayLook.panelAccessibility)
    }

    /// Moves VoiceOver to the hint of the phase `cue` names, or announces how many were found, as `cue` says.
    private func perform(_ cue: ScanOverlayLook.Cue?) {
        switch cue {
        case .readHint(let phase):
            readingHint = phase
        case .announceFound(let count):
            ScanOverlayLook.announceFound(count, locale: locale, announcer: announcer)
        case nil:
            break
        }
    }
}

/// The dimming over the camera's view: all of it, or all but where to aim, which keeps the aim frame's corners.
private struct ScanDimming: Shape {
    let dimming: ScanOverlayLook.Dimming
    let radius: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if case .around(let area) = dimming {
            path.addRoundedRect(in: area, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        }
        return path
    }
}

#Preview("Scan overlay") {
    @Previewable @State var chosen: String?
    let codes = [
        ScanOverlay.Found(
            id: "menu",
            area: CGRect(x: 0.15, y: 0.25, width: 0.3, height: 0.2),
            name: Text(verbatim: "QR code")
        ),
        ScanOverlay.Found(
            id: "ticket",
            area: CGRect(x: 0.55, y: 0.5, width: 0.35, height: 0.15),
            name: Text(verbatim: "Barcode")
        )
    ]
    ThemesPreview {
        MediaBackdrop {
            HStack(spacing: 16) {
                ScanOverlay(phase: .aiming, selection: $chosen, hint: Text(verbatim: "Point at a code"))
                ScanOverlay(phase: .found, found: codes, selection: $chosen, hint: Text(verbatim: "Tap a code"))
                ScanOverlay(
                    phase: .notFound,
                    selection: $chosen,
                    hint: Text(verbatim: "No code found. Hold steady."),
                    onRetry: {}
                )
            }
            .frame(width: 3 * 200 + 32, height: 300)
        }
    }
}
