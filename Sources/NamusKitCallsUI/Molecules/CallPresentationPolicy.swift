import NamusKitCalls

/// How and when an app shows its calls: which call the screen is for, when the full screen, a bar or a tile shows,
/// and how long a call's end stays on screen.
///
/// - **Which call.** The call the person is on or placing; else one ringing here; else one on hold. A second call,
///   ringing here or on hold beside it, is the waiting call.
/// - **The screen.** A call ringing here takes the full screen, unless it rings on the system's own call screen, such
///   as CallKit's, where the app shows it only once it's answered. Any other call shows full screen until the person
///   minimizes it; then a video call that's through shrinks to a floating tile, and any other call to a bar.
/// - **The end.** A call that ends while the screen shows it, with no other call left, shows its end. A hang-up's goes
///   after ``hangUpDisplayDuration``; one that says why the call didn't happen stays until the person closes it or
///   calls again, or, on a minimized call's bar, goes after ``reasonDisplayDuration``.
///
/// ```swift
/// // With CallKit, which rings calls on the system's screen and keeps names off it.
/// let policy = CallPresentationPolicy(ringsOnSystemScreen: true, showsNamesOnSystemScreen: false)
/// ```
public struct CallPresentationPolicy: Sendable, Hashable {
    /// Whether calls to this device ring on the system's own call screen, as with CallKit, so the app's screen shows
    /// such a call only once it's answered.
    public var ringsOnSystemScreen: Bool
    /// Whether a call this device makes takes the person's name, from the ``ParticipantDirectory``, to the system's
    /// call screen and its recent calls. False keeps names off them.
    public var showsNamesOnSystemScreen: Bool
    /// Whether a minimized video call that's through shows as a floating tile of its video, rather than a bar.
    public var minimizesVideoToTile: Bool
    /// How long an answered call may connect before its status says it's still connecting.
    public var stillConnectingAfter: Duration
    /// How long a hang-up's "Call ended" shows before the screen goes.
    public var hangUpDisplayDuration: Duration
    /// How long an end that says why, such as "No answer", shows on a minimized call's bar before it goes. On the full
    /// screen it stays until the person closes it.
    public var reasonDisplayDuration: Duration

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - ringsOnSystemScreen: Whether calls to this device ring on the system's call screen; false by default.
    ///   - showsNamesOnSystemScreen: Whether calls this device makes take names to the system's call screen; true by
    ///     default.
    ///   - minimizesVideoToTile: Whether a minimized video call shows as a tile; true by default.
    ///   - stillConnectingAfter: How long a call connects before it's still connecting; 8 seconds by default.
    ///   - hangUpDisplayDuration: How long a hang-up's end shows; 1 second by default.
    ///   - reasonDisplayDuration: How long an end that says why shows on a minimized call's bar; 2 seconds by default.
    public init(
        ringsOnSystemScreen: Bool = false,
        showsNamesOnSystemScreen: Bool = true,
        minimizesVideoToTile: Bool = true,
        stillConnectingAfter: Duration = .seconds(8),
        hangUpDisplayDuration: Duration = .seconds(1),
        reasonDisplayDuration: Duration = .seconds(2)
    ) {
        precondition(stillConnectingAfter >= .zero, "A wait can't be negative.")
        precondition(hangUpDisplayDuration >= .zero, "A display time can't be negative.")
        precondition(reasonDisplayDuration >= .zero, "A display time can't be negative.")
        self.ringsOnSystemScreen = ringsOnSystemScreen
        self.showsNamesOnSystemScreen = showsNamesOnSystemScreen
        self.minimizesVideoToTile = minimizesVideoToTile
        self.stillConnectingAfter = stillConnectingAfter
        self.hangUpDisplayDuration = hangUpDisplayDuration
        self.reasonDisplayDuration = reasonDisplayDuration
    }

    /// The calls a screen shows from the live calls, oldest first: the call it's for, and a second call ringing here
    /// or on hold beside it.
    static func focus(_ calls: [Call]) -> (shown: Call?, waiting: Call?) {
        let active = calls.last { call in
            switch call.state {
            case .outgoingRinging, .connecting, .connected, .reconnecting: true
            default: false
            }
        }
        let ringingHere = calls.first { $0.state == .incomingRinging }
        let held = calls.last { $0.state == .held }
        if let active {
            return (active, ringingHere ?? held)
        }
        if let ringingHere {
            return (ringingHere, held)
        }
        return (held, nil)
    }

    /// How the app shows `call`, the call the screen is for, live or just ended.
    func presentation(of call: Call?, isMinimized: Bool) -> CallPresentation {
        guard let call else { return .hidden }
        switch call.state {
        case .idle:
            return .hidden
        case .incomingRinging:
            return ringsOnSystemScreen ? .hidden : .screen
        case .ended:
            return isMinimized ? .bar : .screen
        case .outgoingRinging, .connecting, .connected, .reconnecting, .held:
            guard isMinimized else { return .screen }
            return minimizesVideoToTile && call.hasVideo && call.state == .connected ? .tile : .bar
        }
    }

    /// How long the end of a call shows; nil when it stays until the person closes it.
    func displayDuration(of ending: CallEnding, isMinimized: Bool) -> Duration? {
        if ending.closesByItself {
            return hangUpDisplayDuration
        }
        return isMinimized ? reasonDisplayDuration : nil
    }
}
