/// How a pass book times its passes and the lines it keeps on the push relay.
///
/// The defaults suit a relay that keeps a pass's every class for 90 days, takes a pass for 400 and keeps a line for up
/// to 400: passes are made again after 40 to 50 days, each person's on a day of their own, and lines are sent again 60
/// days before the relay would drop them, until every pass made before the revoke has lapsed, at most 64 to a request
/// and one request every 5 seconds. While lines matter, the book asks the relay at most once a day whether it has
/// started afresh and forgotten them.
///
/// ```swift
/// var policy = PassPolicy()
/// policy.requestSpacing = .seconds(10)   // a relay that takes fewer requests from one address
/// ```
public struct PassPolicy: Sendable, Equatable {
    /// How long a pass carries every class it allows: the ``PushPass/softEndDate`` is this long after it's made.
    public var softLife: Duration
    /// How long the relay takes a pass after it's made, for the classes it carries past its soft end. A revoked
    /// audience's line is kept on the relay until every pass made before the revoke is this old.
    public var passLife: Duration
    /// How old a pass gets before it's made again, at the least.
    public var renewAfter: Duration
    /// The most a pass waits past ``renewAfter`` before it's made again. Each audience waits a part of it of its own,
    /// the same every time, so a device's passes don't all come due on one day.
    public var renewJitter: Duration
    /// How long the relay is asked to keep each line, such as a revoked audience's.
    public var lineLife: Duration
    /// How long before the relay would drop a line it's sent again.
    public var resendBeforeLapse: Duration
    /// The least time between two requests of lines to the relay.
    public var requestSpacing: Duration
    /// The most lines one request carries, from 1 to 255.
    public var linesPerRequest: Int
    /// How long the book goes without an answer from the relay, while it holds passes or its lines matter, before it
    /// asks whether the relay has started afresh, and so forgotten the lines, which also gives the relay's clock.
    /// Revoked holders may wake the device for up to this long after the relay starts afresh.
    public var freshStartCheckInterval: Duration

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - softLife: How long a pass carries every class it allows; 90 days by default.
    ///   - passLife: How long the relay takes a pass after it's made; 400 days by default.
    ///   - renewAfter: How old a pass gets before it's made again, at the least; 40 days by default.
    ///   - renewJitter: The most a pass waits past `renewAfter`; 10 days by default.
    ///   - lineLife: How long the relay is asked to keep each line; 399 days by default.
    ///   - resendBeforeLapse: How long before the relay would drop a line it's sent again; 60 days by default.
    ///   - requestSpacing: The least time between two requests of lines; 5 seconds by default.
    ///   - linesPerRequest: The most lines one request carries, from 1 to 255; 64 by default.
    ///   - freshStartCheckInterval: How long the book goes without an answer from the relay, while it holds passes or
    ///     its lines matter, before it asks whether the relay has started afresh; a day by default.
    public init(
        softLife: Duration = .seconds(90 * 86_400),
        passLife: Duration = .seconds(400 * 86_400),
        renewAfter: Duration = .seconds(40 * 86_400),
        renewJitter: Duration = .seconds(10 * 86_400),
        lineLife: Duration = .seconds(399 * 86_400),
        resendBeforeLapse: Duration = .seconds(60 * 86_400),
        requestSpacing: Duration = .seconds(5),
        linesPerRequest: Int = 64,
        freshStartCheckInterval: Duration = .seconds(86_400)
    ) {
        self.softLife = softLife
        self.passLife = passLife
        self.renewAfter = renewAfter
        self.renewJitter = renewJitter
        self.lineLife = lineLife
        self.resendBeforeLapse = resendBeforeLapse
        self.requestSpacing = requestSpacing
        self.linesPerRequest = linesPerRequest
        self.freshStartCheckInterval = freshStartCheckInterval
    }
}
