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
/// - `notices`: lines about the call under the header, such as a poor connection.
/// - `corner`: your own camera, resting at the top trailing corner, clear of the header and the controls, which
///   people drag to another corner.
/// - `minimizedTile`: the call made small: while `isMinimized` is on, the template draws only this tile, in a corner
///   people can drag it from, and a tap on it makes the call full again. Leave it out where the app shows the call as
///   a bar of its own instead.
///
/// ```swift
/// CallTemplate(phase: call.phase, isMinimized: $isCallSmall, chromeHidesAfter: call.hasVideo ? .seconds(5) : nil) {
///     CallControls(call)
/// } background: {
///     RemoteVideo(call)
/// } header: {
///     CallHeader(call.title, status: call.status)
/// } corner: {
///     LocalVideo(call)
/// } minimizedTile: {
///     RemoteVideo(call)
///         .frame(width: 96, height: 128)
/// }
/// ```
///
/// Given `chromeHidesAfter`, as on a video call, the header, notices and controls fade away together once the call is
/// connected and nobody has touched the screen for that long on the view's clock, and a tap on the call brings them
/// back; they never hide while VoiceOver or Switch Control runs, or before the call connects.
///
/// VoiceOver reads the template as a container: the header and notices, the stage and your camera, then the controls.
/// The minimized tile is one button, read by the app's words in it. The template writes to the log under
/// "ui.call-template": at notice when the full call appears and goes, each phase as the call is first shown and as it
/// changes, and the call made small and full again. Never the app's words.
///
/// Don't use it for a call's history, which takes a ``ListTemplate`` of ``CallRow``s.
///
/// - Made of: the template frame, a full-bleed stage with the theme's legibility scrim under its chrome, fading in the
///   theme's standard motion, and `snapsToCorners(allowed:corner:)` for your camera and the minimized tile.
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
    ///   - notices: Lines about the call, under the header. None by default.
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

    /// The full call: the stage over the background, with the header and notices above and the controls below.
    private func fullCall(chromeHides: Bool) -> some View {
        TemplateFrame(
            CallTemplateEvents.self,
            phase: .loaded,
            refresh: nil,
            hasSideColumn: false
        ) { arrangement in
            TemplateStage(isChromeShown: isChromeShown || !chromeHides) {
                background
            } content: {
                ZStack {
                    stage
                    if Corner.self != EmptyView.self {
                        corner
                            .snapsToCorners(corner: $cornerPlace)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if chromeHides {
                        isChromeShown.toggle()
                    }
                }
            } top: {
                if Header.self != EmptyView.self || Notices.self != EmptyView.self {
                    VStack(spacing: theme.spacing.small) {
                        header
                        notices
                    }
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

    /// The call made small: the app's tile in a corner people drag it from, which makes the call full again when
    /// tapped; nothing that takes a tap where the app shows the call as a bar of its own.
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
                .snapsToCorners(corner: $tilePlace)
            }
        }
    }
}

/// A call's rules: when its chrome hides and how long it waits. Pure value code: it writes nothing to the log.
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
