import NamusKitCore
import SwiftUI

/// A voice or video call's screen: the app's video or a photo edge to edge, who's on the call at the top, the controls
/// at the bottom, and the call made small in a corner tile people can drag.
///
/// The app passes the call's ``CallPhase`` and its parts; the template lays them out over the background, in portrait
/// and landscape, and writes the call's phases. Each part is a slot the app fills or leaves out:
///
/// - `controls`: the call's buttons, such as mute, camera, speaker and end, at the bottom.
/// - `background`: the remote video, or a blurred photo of the person, edge to edge under the bars. Over it, the
///   header and controls lie on the theme's legibility scrim, so they read on any picture.
/// - `header` or `stage`: who's on the call and how long it has run, such as a ``CallHeader``, at the top; or the
///   participants' tiles between the header and the controls.
/// - `notices`: lines about the call under the header, such as an ``InlineNotice`` over media saying the connection
///   is poor, which stay while the header and controls fade away.
/// - `corner`: your own camera, resting at the top trailing corner, clear of the header and the controls, which
///   people drag to another corner.
/// - `minimizedTile`: the call made small: while `isMinimized` is on, the template draws only this tile, in a corner
///   people can drag it from, as a button named "Return to call" that makes the call full again. Leave it out where
///   the app shows the call as a bar of its own instead.
///
/// ```swift
/// CallTemplate(phase: call.phase, isMinimized: $isCallSmall, chromeHidesAfter: call.hasVideo ? .seconds(5) : nil) {
///     CallControls(call)
/// } background: {
///     RemoteVideo(call)
/// } header: {
///     CallHeader(call.title, status: call.status)
/// } notices: {
///     if call.isConnectionPoor {
///         InlineNotice("Poor connection", systemImage: "wifi.exclamationmark", onMedia: true)
///     }
/// } corner: {
///     LocalVideo(call)
///         .accessibilityElement(children: .combine)
///         .accessibilityLabel("Your camera")
/// } minimizedTile: {
///     RemoteVideo(call)
///         .frame(width: 96, height: 128)
/// }
/// ```
///
/// Given `chromeHidesAfter`, as on a video call, the header and controls fade away together once the call is connected
/// and nobody has touched the screen for that long on the view's clock, and a tap anywhere on the call brings them
/// back, as "Show controls" does for Voice Control and Full Keyboard Access; they never hide while VoiceOver or Switch
/// Control runs, or before the call connects. The notices stay.
///
/// VoiceOver reads the template as a container: the header, the notices, the stage and your camera, then the
/// controls. The minimized tile is one button, read as "Return to call", then the app's words in it, such as who's on
/// the call; give a tile of video alone words of its own where it should say more. The template writes to the log
/// under "ui.call-template": at notice when the full call appears and goes, each phase as the call is first shown and
/// as it changes, and the call made small and full again. Never the app's words.
///
/// Don't use it for a call's history, which takes a ``ListTemplate`` of ``CallRow``s.
///
/// - Made of: the template frame, a full-bleed stage with the theme's legibility scrim under its chrome, fading in the
///   theme's standard motion, which a tap anywhere or its "Show controls" brings back, and
///   `snapsToCorners(allowed:corner:)` for your camera and the minimized tile.
/// - Used by: an app's voice and video call screens.
public struct CallTemplate<
    Controls: View, Background: View, Header: View, Stage: View, Notices: View, Corner: View, Tile: View
>: View {
    private let phase: CallPhase
    private let isMinimized: Binding<Bool>
    private let chromeHidesAfter: Duration?
    private let controls: Controls
    private let background: Background
    private let header: Header
    private let stage: Stage
    private let notices: Notices
    private let corner: Corner
    private let tile: Tile

    @State private var isChromeShown = true
    /// How many times people touched the chrome, each of which starts its wait again.
    @State private var touches = 0
    @State private var cornerPlace = ScreenCorner.topTrailing
    @State private var tilePlace = ScreenCorner.bottomTrailing

    /// Creates a call's screen.
    ///
    /// - Parameters:
    ///   - phase: Where the call is.
    ///   - isMinimized: Whether the call is made small: the template draws only the minimized tile, and a tap on it
    ///     turns this off. Off by default.
    ///   - chromeHidesAfter: How long the connected call waits, untouched, before its chrome fades away, as on a
    ///     video call; nil, the default, keeps it.
    ///   - controls: The call's buttons, at the bottom.
    ///   - background: The video or photo edge to edge under everything. None by default.
    ///   - header: Who's on the call, at the top. None by default.
    ///   - stage: The participants, between the header and the controls. None by default.
    ///   - notices: Lines about the call, under the header, which stay while the chrome fades. None by default.
    ///   - corner: Your own camera, in a corner people drag it from. None by default.
    ///   - minimizedTile: The call made small. None by default.
    public init(
        phase: CallPhase,
        isMinimized: Binding<Bool> = .constant(false),
        chromeHidesAfter: Duration? = nil,
        @ViewBuilder controls: () -> Controls,
        @ViewBuilder background: () -> Background = { EmptyView() },
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder stage: () -> Stage = { EmptyView() },
        @ViewBuilder notices: () -> Notices = { EmptyView() },
        @ViewBuilder corner: () -> Corner = { EmptyView() },
        @ViewBuilder minimizedTile: () -> Tile = { EmptyView() }
    ) {
        self.phase = phase
        self.isMinimized = isMinimized
        self.chromeHidesAfter = chromeHidesAfter
        self.controls = controls()
        self.background = background()
        self.header = header()
        self.stage = stage()
        self.notices = notices()
        self.corner = corner()
        tile = minimizedTile()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.viewClock) private var clock
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlOn
    @EnvironmentLog private var log

    /// The call.
    public var body: some View {
        let hides = CallTemplateLook.chromeHides(
            phase: phase,
            after: chromeHidesAfter,
            isAssistiveTechnologyOn: isVoiceOverOn || isSwitchControlOn
        )
        Group {
            if isMinimized.wrappedValue {
                minimizedCall
            } else {
                fullCall(chromeHides: hides)
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            CallTemplateEvents(log: log).callPhase(phase)
        }
        .onChange(of: isMinimized.wrappedValue) { _, isSmall in
            let events = CallTemplateEvents(log: log)
            if isSmall {
                events.minimized()
            } else {
                events.restored()
            }
        }
        .onChange(of: hides) { _, hides in
            if !hides {
                isChromeShown = true
            }
        }
        .task(id: CallTemplateLook.ChromeWait(hides: hides, isShown: isChromeShown, touches: touches)) {
            guard hides, isChromeShown, let chromeHidesAfter else { return }
            if await CallTemplateLook.idle(for: chromeHidesAfter, stopwatch: clock.stopwatch()) {
                isChromeShown = false
            }
        }
    }

    /// The full call: the notices and the stage over the background, with the header above and the controls below,
    /// which fade away where the chrome hides, while the notices stay.
    private func fullCall(chromeHides: Bool) -> some View {
        TemplateFrame(
            CallTemplateEvents.self,
            phase: .loaded,
            refresh: nil
        ) { arrangement in
            TemplateStage(
                isChromeShown: isChromeShown || !chromeHides,
                togglesChrome: chromeToggle(hides: chromeHides)
            ) {
                background
            } content: {
                stageContent(margin: arrangement.margin)
            } top: {
                if Header.self != EmptyView.self {
                    header
                        .padding(.horizontal, arrangement.margin)
                        .padding(.vertical, theme.spacing.small)
                        .simultaneousGesture(TapGesture().onEnded { touches += 1 })
                }
            } bottom: {
                controls
                    .padding(.horizontal, arrangement.margin)
                    .padding(.vertical, theme.spacing.medium)
                    .simultaneousGesture(TapGesture().onEnded { touches += 1 })
            }
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { _ in
            EmptyView()
        } bottom: {
            EmptyView()
        }
    }

    /// What a tap on the call runs, and "Show controls": shows or hides the chrome where it `hides`, and nothing where
    /// it doesn't.
    private func chromeToggle(hides: Bool) -> @MainActor () -> Void {
        let isChromeShown = $isChromeShown
        return {
            if hides {
                isChromeShown.wrappedValue.toggle()
            }
        }
    }

    /// Between the chrome: the notices at the margins, which stay as it fades, then the stage, with your camera in a
    /// corner of the room it leaves.
    private func stageContent(margin: CGFloat) -> some View {
        VStack(spacing: theme.spacing.small) {
            TemplateSlot(notices) { parts in
                VStack(spacing: theme.spacing.small) {
                    parts
                }
                .padding(.horizontal, margin)
            }
            ZStack {
                stage
                if Corner.self != EmptyView.self {
                    corner
                        .snapsToCorners(corner: $cornerPlace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The call made small: the app's tile in a corner people drag it from, a button named "Return to call" that makes
    /// the call full again; nothing that takes a tap where the app shows the call as a bar of its own.
    private var minimizedCall: some View {
        ZStack {
            Color.clear
                .allowsHitTesting(false)
            if Tile.self != EmptyView.self {
                Button {
                    isMinimized.wrappedValue = false
                } label: {
                    tile
                }
                .buttonStyle(.plain)
                .viewAccessibility(CallTemplateLook.minimizedTile)
                .snapsToCorners(corner: $tilePlace)
            }
        }
    }
}

/// A call's rules: when its chrome hides and how long it waits, and what VoiceOver reads of the call made small, with
/// its words. Pure value code: it writes nothing to the log.
enum CallTemplateLook {
    /// What the chrome's wait starts again for: whether it may hide at all, whether it shows, and each touch.
    struct ChromeWait: Hashable {
        let hides: Bool
        let isShown: Bool
        let touches: Int
    }

    /// Whether a call in `phase` hides its chrome once untouched for the app's `idleTime`: only once connected, only
    /// where the app gives a time, and never while VoiceOver or Switch Control runs, whose people need it in place.
    static func chromeHides(phase: CallPhase, after idleTime: Duration?, isAssistiveTechnologyOn: Bool) -> Bool {
        phase == .connected && idleTime != nil && !isAssistiveTechnologyOn
    }

    /// Waits `idleTime` on `stopwatch`: true once it has passed, false where the wait was cancelled, as it is by a
    /// touch, a change of phase or the screen going.
    static func idle(for idleTime: Duration, stopwatch: Stopwatch) async -> Bool {
        do {
            try await stopwatch.sleep(for: idleTime)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    /// The call made small: one button, named "Return to call" in the kit's words, then the app's words in its tile,
    /// such as who's on the call, so a tile of video alone is named too; Voice Control answers to "Return to call".
    static let minimizedTile = ViewAccessibility(
        label: .wordsThenOwn(.kit(returnToCallWords)),
        inputLabels: [.kit(returnToCallWords)]
    )

    /// "Return to call": the name of the button a call made small is, which makes it full again.
    static var returnToCallWords: LocalizedStringResource {
        LocalizedStringResource(
            "call-template.return-to-call",
            defaultValue: "Return to call",
            bundle: #bundle,
            comment: """
                The name of a small tile showing a call in progress, such as its video, in a corner of the screen: \
                activating it makes the call full screen again.
                """
        )
    }
}

/// What a call template writes to the log, under "ui.call-template": the entries every template writes, each phase
/// as the call is first shown and changes, and the call made small and full again.
struct CallTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.call-template"

    let log: Log

    /// Events written to `log`, under the call template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The call showed `phase`, as it was first drawn or as it changed.
    func callPhase(_ phase: CallPhase) {
        log.notice("callPhase phase=\(name: phase)")
    }

    /// The call was made small.
    func minimized() {
        log.notice("minimized")
    }

    /// The call was made full again.
    func restored() {
        log.notice("restored")
    }
}
