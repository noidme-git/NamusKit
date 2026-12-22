import NamusKitCore
import SwiftUI

extension View {
    /// Tells the app when this view's video may play by itself, as a feed's videos do. The kit plays nothing: the app
    /// plays and pauses its own player as `mayPlay` says, without sound until the person turns it on.
    ///
    /// A video may play by itself only while at least half of it shows in its scroll view, with the device's Auto-Play
    /// Video Previews on, and Low Power Mode, Reduce Motion and VoiceOver off. The kit sets `mayPlay` as each of those
    /// changes. The app sets it too, as the person plays or pauses the video with the app's own control: a pause holds,
    /// through scrolling away and back, until the person plays it again, and a video the person started plays,
    /// whatever the settings and however little of it shows, until none of it shows or another screen covers it. A
    /// video none of which shows never plays: the kit sets `mayPlay` back at once.
    ///
    /// ```swift
    /// @State private var mayPlay = false
    ///
    /// VideoSurface(player) // The app's video, without the system's controls.
    ///     .overlay(alignment: .bottomLeading) {
    ///         Button(mayPlay ? "Pause" : "Play", systemImage: mayPlay ? "pause.fill" : "play.fill") {
    ///             mayPlay.toggle()
    ///         }
    ///     }
    ///     .autoplaysWhenVisible($mayPlay)
    ///     .onChange(of: mayPlay) { _, mayPlay in
    ///         mayPlay ? player.play() : player.pause()
    ///     }
    /// ```
    ///
    /// The person's play and pause reach the kit only through `mayPlay`, so the app's control sets it, and the player
    /// follows it and nothing else. A pause the kit never hears of, such as one made with controls the player draws
    /// itself, doesn't hold: the video plays by itself again as it next comes into view.
    ///
    /// Use it on a video in a scroll view, which tells it how much of the video shows; under another screen, the
    /// video is out of view. Keep a pause people can see on the player, so they can stop anything that moves, and
    /// never start its sound by itself. A pause lasts as long as the view keeps its state. The modifier adds nothing
    /// VoiceOver reads, and writes each change in whether the video may play to the log, at debug, with why not: out
    /// of view, a setting, or the person's pause, never which setting.
    ///
    /// - Parameter mayPlay: Whether the video may play now: set by the kit as the video comes into view and leaves it,
    ///   and as the settings change; set by the app as the person plays and pauses it.
    /// - Made of: SwiftUI's scroll visibility, the device's settings and the person's accessibility settings.
    /// - Used by: ``PagedFeedTemplate``'s pages, and an app's videos.
    public func autoplaysWhenVisible(_ mayPlay: Binding<Bool>) -> some View {
        modifier(AutoplayModifier(mayPlay: mayPlay))
    }
}

/// Keeps a view's ``AutoplayState``, tells it each change it sees, and hands its decisions to the app's binding.
///
/// Each input reaches the state from the one place that reads it fresh: Reduce Motion and VoiceOver as the view appears
/// and from their change handlers, which SwiftUI runs on the view as it is now; the device's settings as the view
/// appears and as its task hears them change. The task keeps the copy of the view it started with, whose environment
/// values are those of the moment the video appeared, so it records nothing but what it hears.
private struct AutoplayModifier: ViewModifier {
    @Binding var mayPlay: Bool

    @State private var state = AutoplayState()

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @Environment(\.autoplayDeviceSettings) private var deviceSettings
    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange(threshold: AutoplayState.visibleShare) { isInView in
                settle { $0.isReportedInView = isInView }
            }
            .onScrollVisibilityChange(threshold: AutoplayState.partlyVisibleShare) { isPartlyInView in
                settle { $0.isReportedPartlyInView = isPartlyInView }
            }
            .onAppear {
                settle { state in
                    state.isShown = true
                    state.deviceAllows = deviceSettings.allows()
                    state.reducesMotion = theme.settings.reducesMotion
                    state.isVoiceOverRunning = isVoiceOverRunning
                }
            }
            .onDisappear {
                settle { $0.isShown = false }
            }
            .onChange(of: theme.settings.reducesMotion) { _, reducesMotion in
                settle { $0.reducesMotion = reducesMotion }
            }
            .onChange(of: isVoiceOverRunning) { _, isRunning in
                settle { $0.isVoiceOverRunning = isRunning }
            }
            .onChange(of: mayPlay) {
                // The binding's value now, not the one the change reports: a change SwiftUI reports late can carry a
                // value autoplay has since replaced, which would read as the person's.
                let value = mayPlay
                settle { $0.bindingChanged(to: value) }
            }
            .task {
                // Listening from here, then read once more: a change made before the listening began isn't missed.
                let changes = deviceSettings.changes()
                settle { $0.deviceAllows = deviceSettings.allows() }
                for await _ in changes {
                    settle { $0.deviceAllows = deviceSettings.allows() }
                }
            }
    }

    /// Applies `change`, then hands out the decision where it changed: to the log, once, and to the app's binding.
    private func settle(_ change: (inout AutoplayState) -> Void) {
        var next = state
        change(&next)
        let decision = next.decide(events: AutoplayEvents(log: log))
        state = next
        if let decision, mayPlay != decision.isAllowed {
            mayPlay = decision.isAllowed
        }
    }
}

/// What autoplay knows and decides, as one value its view keeps: whether the view shows and how much of it, the
/// settings that hold a video, a person's play or pause, and the decision last handed out. The one owner of autoplay's
/// rules, so the tests run each of them without a screen.
struct AutoplayState {
    /// How much of the view must show for its video to play by itself: half.
    static let visibleShare = 0.5
    /// How much of the view must show for a video the person started to play on: any of it, as the least share a
    /// scroll view reports, since in a stack that isn't lazy a view scrolled away never disappears, and none of it
    /// showing is the only sign it left.
    static let partlyVisibleShare = 0.01

    /// Why a video may not play by itself, as the log names it.
    enum Reason: CaseIterable, Sendable {
        /// Less than half of it shows, another screen covers it, or its scroll view hasn't said yet; for a video the
        /// person started, none of it shows.
        case outOfView
        /// A setting holds it: Auto-Play Video Previews off, or Low Power Mode, Reduce Motion or VoiceOver on.
        case settings
        /// The person paused it, and hasn't played it since.
        case pausedByPerson
    }

    /// Whether a video may play by itself, and why not.
    enum Decision: Equatable, Sendable {
        /// It may.
        case allowed
        /// It may not, for the reason.
        case notAllowed(Reason)

        /// Whether it may.
        var isAllowed: Bool {
            self == .allowed
        }
    }

    /// Whether the view shows: from its appearing until it goes, as under another screen.
    var isShown = false
    /// Whether at least ``visibleShare`` of the view shows in its scroll view, as the scroll view last said.
    var isReportedInView = false
    /// Whether any of the view, ``partlyVisibleShare`` of it, shows in its scroll view, as the scroll view last said.
    var isReportedPartlyInView = false
    /// Whether the device lets a video play by itself: Auto-Play Video Previews on, and Low Power Mode off.
    var deviceAllows = false
    /// Whether Reduce Motion is on.
    var reducesMotion = false
    /// Whether VoiceOver is running.
    var isVoiceOverRunning = false
    /// Whether the person paused the video, and hasn't played it since.
    private(set) var isPausedByPerson = false
    /// Whether the person played the video, and it has played since, neither paused nor stopped for leaving view.
    private(set) var isPlayingByPerson = false
    /// The decision last handed out; nil before the first.
    private var handedOut: Decision?
    /// The binding's value as autoplay last knew it: the one it last handed out, or the person's since.
    private var known: Bool?

    /// The decision now: out of view first, then a setting, then the person's pause, so the reason never says more
    /// than the first that holds. A video the person started may play while any of it shows, whatever the settings.
    var decision: Decision {
        if isPlayingByPerson {
            return isShown && isReportedPartlyInView ? .allowed : .notAllowed(.outOfView)
        }
        if !isShown || !isReportedInView {
            return .notAllowed(.outOfView)
        }
        if !deviceAllows || reducesMotion || isVoiceOverRunning {
            return .notAllowed(.settings)
        }
        return isPausedByPerson ? .notAllowed(.pausedByPerson) : .allowed
    }

    /// Hands out the decision now, where it differs from the last one or from the binding as autoplay knows it, as
    /// when a video the person started leaves view: written once to `events`, and returned for the view to hand the
    /// app's binding; nil while the last one holds. Handing out a stop ends the person's play.
    mutating func decide(events: AutoplayEvents) -> Decision? {
        let decision = self.decision
        guard decision != handedOut || decision.isAllowed != known else { return nil }
        handedOut = decision
        known = decision.isAllowed
        if !decision.isAllowed {
            isPlayingByPerson = false
        }
        events.allowed(decision)
        return decision
    }

    /// Takes the app's binding holding `value` after it changed. A value autoplay knows already, such as the one it
    /// handed out, said back, changes nothing; any other is the person's, through the app's control: a pause holds
    /// until they play the video again, and their play until they pause it or it leaves view.
    mutating func bindingChanged(to value: Bool) {
        guard value != known else { return }
        known = value
        isPausedByPerson = !value
        isPlayingByPerson = value
    }
}

/// What autoplay writes to the log, under "ui.autoplay": each change in whether a video may play by itself.
struct AutoplayEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.autoplay"

    /// Events written to `log`, under autoplay's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// Whether a video may play by itself changed: on, or off with why, never which setting holds it, since the
    /// accessibility settings say something about a person's health.
    func allowed(_ decision: AutoplayState.Decision) {
        switch decision {
        case .allowed:
            log.debug("allowed isOn=true")
        case .notAllowed(let reason):
            log.debug("allowed isOn=false reason=\(name: reason)")
        }
    }
}
