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
///   people can drag it from, as a button named "Return to Call" that makes the call full again. Leave it out where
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
/// and nobody has touched them for that long on the view's clock; they never hide while VoiceOver or Switch Control
/// runs, or before the call connects, and the notices stay. A tap on the call shows and hides them: while they show,
/// a tap on the video, a notice or the room between the parts hides them at once, and while they're hidden, a tap
/// anywhere brings them back. A tap on the header or the controls starts the wait again, and a part of the stage with
/// a tap of its own, such as a button on a participant's tile, keeps its tap and leaves them as they are. While
/// they're hidden, Voice Control and Full Keyboard Access reach one button, "Show Controls", which brings them back to
/// stay until the next touch, as those move through them with no touch to start the wait again.
///
/// VoiceOver reads the template as a container: the header, the notices, the stage and your camera, then the
/// controls. The minimized tile is one button, read as "Return to Call", then the app's words in it, such as who's on
/// the call; give a tile of video alone words of its own where it should say more. The template writes to the log
/// under "ui.call-template": at notice when the full call appears and goes, each phase as the call is first shown and
/// as it changes, and the call made small and full again. Never the app's words.
///
/// Don't use it for a call's history, which takes a ``ListTemplate`` of ``CallRow``s.
///
/// - Made of: the template frame, a full-bleed stage with the theme's legibility scrim under its chrome, fading in the
///   theme's standard motion, which a tap on the call hides and brings back, and its "Show Controls" brings back, and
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

    @State private var chrome = CallTemplateLook.Chrome()
    @State private var cornerPlace = ScreenCorner.topTrailing
    @State private var tilePlace = ScreenCorner.bottomTrailing
    /// How tall the notices are with the space under them, as last laid out: what the stage keeps for them, so the
    /// header yields it and they stay whole; 0 with none.
    @State private var noticesRoom: CGFloat = 0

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
                chrome.show()
            }
        }
        .task(id: CallTemplateLook.ChromeWait(hides: hides, chrome: chrome)) {
            guard chrome.waits(hides: hides), let chromeHidesAfter else { return }
            if await CallTemplateLook.idle(for: chromeHidesAfter, stopwatch: clock.stopwatch()) {
                chrome.idled()
            }
        }
    }

    /// The full call: the notices and the stage over the background, with the header above and the controls below,
    /// which fade away where the chrome hides, while the notices stay.
    private func fullCall(chromeHides: Bool) -> some View {
        TemplateScreen(CallTemplateEvents.self) { arrangement in
            TemplateStage(
                isChromeShown: chrome.isShown || !chromeHides,
                onChromeRequest: chromeRequest(hides: chromeHides),
                contentKeeps: noticesRoom
            ) {
                background
            } content: {
                stageContent(margin: arrangement.margin)
            } top: {
                header
                    .padding(.horizontal, arrangement.margin)
                    .padding(.vertical, theme.spacing.small)
                    .simultaneousGesture(TapGesture().onEnded { chrome.touched() })
            } bottom: {
                controls
                    .padding(.horizontal, arrangement.margin)
                    .padding(.vertical, theme.spacing.medium)
                    .simultaneousGesture(TapGesture().onEnded { chrome.touched() })
            }
        }
    }

    /// What the stage asks of the chrome, taken where it `hides`: a tap shows or hides it, and "Show Controls" brings
    /// it back to stay until the next touch. Nothing where it doesn't hide.
    private func chromeRequest(hides: Bool) -> @MainActor (TemplateStageLook.ChromeRequest) -> Void {
        let chrome = $chrome
        return { request in
            if hides {
                chrome.wrappedValue.take(request)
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
                // Whole, at their own height, never cut short to fit: the stage leaves them their room.
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    noticesRoom = height + theme.spacing.small
                }
                .onDisappear {
                    noticesRoom = 0
                }
            }
            ZStack {
                stage
                TemplateSlot(corner) { _ in
                    corner
                        .snapsToCorners(corner: $cornerPlace)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// The call made small: the app's tile in a corner people drag it from, a button named "Return to Call" that makes
    /// the call full again; nothing that takes a tap where the app shows the call as a bar of its own.
    private var minimizedCall: some View {
        ZStack {
            Color.clear
                .allowsHitTesting(false)
            TemplateSlot(tile) { _ in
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

/// A call's rules: when its chrome hides and how long it waits, what shows, hides and keeps it, and what VoiceOver
/// reads of the call made small, with its words. Pure value code: it writes nothing to the log.
enum CallTemplateLook {
    /// A call's chrome as people move it: whether it shows, whether it's kept until the next touch, and the touches
    /// that start its wait again. The template keeps one.
    struct Chrome: Hashable {
        /// Whether the header and the controls show.
        private(set) var isShown = true
        /// Whether the chrome stays until the next touch, as after "Show Controls" activated without one.
        private(set) var isKept = false
        /// How many times people touched the header or the controls, each of which starts the wait again.
        private(set) var touches = 0

        /// Whether the chrome waits to hide, on a call that `hides` it: while it shows and isn't kept.
        func waits(hides: Bool) -> Bool {
            hides && isShown && !isKept
        }

        /// Takes what people asked of it on the stage. A tap, a touch, ends a keep and shows hidden chrome or hides
        /// shown chrome at once; "Show Controls", activated without a touch, brings it back and keeps it until the
        /// next touch.
        mutating func take(_ request: TemplateStageLook.ChromeRequest) {
            switch request {
            case .tap:
                isKept = false
                isShown.toggle()
            case .showControls:
                isShown = true
                isKept = true
            }
        }

        /// People touched the header or the controls: the wait starts again, and a keep ends.
        mutating func touched() {
            touches += 1
            isKept = false
        }

        /// The chrome can't hide any more, as the call isn't connected or VoiceOver runs: it shows.
        mutating func show() {
            isShown = true
        }

        /// Nobody touched the call for its idle time: the chrome hides.
        mutating func idled() {
            isShown = false
        }
    }

    /// What the chrome's wait starts again for: whether it may hide at all, and any change to the chrome, a touch
    /// included.
    struct ChromeWait: Hashable {
        let hides: Bool
        let chrome: Chrome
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

    /// The call made small: one button, named "Return to Call" in the kit's words, then the app's words in its tile,
    /// such as who's on the call, so a tile of video alone is named too; Voice Control answers to "Return to Call".
    static let minimizedTile = ViewAccessibility(
        label: .wordsThenOwn(.kit(returnToCallWords)),
        inputLabels: [.kit(returnToCallWords)]
    )

    /// "Return to Call": the name of the button a call made small is, which makes it full again.
    static var returnToCallWords: LocalizedStringResource {
        LocalizedStringResource(
            "call-template.return-to-call",
            defaultValue: "Return to Call",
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
