import Foundation

/// How a ``RelayHealth`` treats relays that fail and refuse: when one rests, for how long, how long its writes pause
/// after a refusal, and which relays never rest or pause.
///
/// - **Rest.** After ``failuresBeforeRest`` failures in a row, such as connections that don't open, writes with no
///   answer and `error:` answers, a relay rests for ``firstRest``. Once a rest has ended, one more failure rests it
///   again, each rest twice as long as the last, up to ``longestRest``. A relay that answers, but not as a relay does,
///   rests ``brokenAnswerRest`` at once.
/// - **Write pauses.** A refusal whose code has a ``firstWritePause`` pauses writes to the relay for that long, while
///   reads go on. Each pause after it, until a write is accepted, is twice as long as the last, up to
///   ``longestWritePause``.
/// - **Exempt relays.** The ``exempt`` relays, such as an app's own and those a person added by hand, never rest and
///   never have their writes paused: only their write budget slows them.
///
/// The defaults rest a relay a minute after 3 failures, up to an hour, and 6 hours after a broken answer; and pause
/// writes a minute after `rate-limited:`, and 15 minutes after `blocked:`, `restricted:` and a final `pow:`, each up to
/// 6 hours. No relay is exempt by default.
///
/// ```swift
/// var policy = RelayHealthPolicy(exempt: [ownRelay])
/// policy.firstWritePause[.invalid] = .seconds(300)    // this app's relays refuse `invalid:` only for good reason
/// let pool = RelayPool(relays: relays, health: policy, log: log)
/// ```
public struct RelayHealthPolicy: Sendable, Equatable {
    /// The relays that never rest and never have their writes paused, such as the app's own and those a person added
    /// by hand.
    public var exempt: Set<URL>

    /// How many failures in a row rest a relay the first time; at least 1.
    public var failuresBeforeRest: Int

    /// How long a relay's first rest lasts; each after it lasts twice as long as the last.
    public var firstRest: Duration

    /// The longest a rest after failures lasts.
    public var longestRest: Duration

    /// How long a relay rests once it answers, but not as a relay does, as a server that refuses the WebSocket
    /// handshake with a status that asks for no retry.
    public var brokenAnswerRest: Duration

    /// How long the first pause on writes lasts after a refusal with each code; a code without one pauses nothing.
    public var firstWritePause: [RelayReason.Code: Duration]

    /// The longest a pause on writes lasts.
    public var longestWritePause: Duration

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - exempt: The relays that never rest and never have their writes paused; none by default.
    ///   - failuresBeforeRest: How many failures in a row rest a relay the first time; 3 by default.
    ///   - firstRest: How long the first rest lasts; a minute by default.
    ///   - longestRest: The longest a rest lasts; an hour by default.
    ///   - brokenAnswerRest: How long a relay that answers, but not as a relay, rests; 6 hours by default.
    ///   - firstWritePause: How long the first pause on writes lasts after a refusal with each code: by default a
    ///     minute for `rate-limited:`, and 15 minutes for `blocked:`, `restricted:` and a `pow:` that's final.
    ///   - longestWritePause: The longest a pause on writes lasts; 6 hours by default.
    public init(
        exempt: Set<URL> = [],
        failuresBeforeRest: Int = 3,
        firstRest: Duration = .seconds(60),
        longestRest: Duration = .seconds(60 * 60),
        brokenAnswerRest: Duration = .seconds(6 * 60 * 60),
        firstWritePause: [RelayReason.Code: Duration] = [
            .rateLimited: .seconds(60),
            .blocked: .seconds(15 * 60),
            .restricted: .seconds(15 * 60),
            .proofOfWork: .seconds(15 * 60)
        ],
        longestWritePause: Duration = .seconds(6 * 60 * 60)
    ) {
        self.exempt = exempt
        self.failuresBeforeRest = failuresBeforeRest
        self.firstRest = firstRest
        self.longestRest = longestRest
        self.brokenAnswerRest = brokenAnswerRest
        self.firstWritePause = firstWritePause
        self.longestWritePause = longestWritePause
    }
}

extension RelayHealthPolicy {
    /// How long a relay rests after `rests` rests in a row: ``firstRest``, doubled for each, up to ``longestRest``.
    func rest(after rests: Int) -> Duration {
        Self.doubled(firstRest, times: rests, upTo: longestRest)
    }

    /// How long writes pause after a refusal with `code`, following `pauses` pauses in a row: its
    /// ``firstWritePause``, doubled for each, up to ``longestWritePause``; `nil` when the code pauses nothing.
    func writePause(after code: RelayReason.Code, pauses: Int) -> Duration? {
        firstWritePause[code].map { Self.doubled($0, times: pauses, upTo: longestWritePause) }
    }

    /// `duration` doubled `times` times, up to `longest`.
    private static func doubled(_ duration: Duration, times: Int, upTo longest: Duration) -> Duration {
        var doubled = min(duration, longest)
        for _ in 0..<max(0, times) where doubled < longest {
            doubled = min(doubled * 2, longest)
        }
        return doubled
    }
}
