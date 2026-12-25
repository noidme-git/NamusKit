/// The choices an app makes about invites: how long a link and a code last, and whether someone who scans the code on
/// the screen becomes a contact without the person answering.
///
/// An invite is a pass anyone holding it can use until it expires, so each kind gets only the life it needs: days for
/// a link sent to one person, minutes for a code shown to someone standing there.
///
/// ```swift
/// let invites = InviteModel(
///     identity: identity,
///     contacts: store,
///     blocks: blocks.reader,
///     format: links,
///     delivery: outbox,
///     policy: InvitePolicy(linkLifetime: .seconds(24 * 60 * 60))
/// )
/// ```
///
/// Lifetimes shorter than a second count as a second, whether they're given to the initialiser or set later:
/// invites carry whole seconds.
public struct InvitePolicy: Sendable, Hashable {
    /// The shortest life an invite has.
    static let minimumLifetime = Duration.seconds(1)

    /// How long a link lasts once it's made; 7 days by default.
    public var linkLifetime: Duration {
        didSet { linkLifetime = max(linkLifetime, Self.minimumLifetime) }
    }

    /// How long a code shown on the screen lasts before a new one takes its place; 5 minutes by default.
    public var codeLifetime: Duration {
        didSet { codeLifetime = max(codeLifetime, Self.minimumLifetime) }
    }

    /// Whether a request that comes with the code on the screen is accepted at once, while the code shows; false by
    /// default, when every request waits for the person's answer.
    ///
    /// Whoever presents the code first becomes a contact: someone standing there, or anyone with a photo of the
    /// screen. So turn it on only for a flow made for scanning in person, and keep the code's life short. Each code is
    /// single use: the first request with it uses it up, and a new code takes its place. A request whose name is like
    /// a contact's isn't accepted: it uses the code up all the same, and waits for the person's answer with its
    /// warning. Requests with a code used already, or that come once the code is put away, wait like any other.
    public var acceptsRequestsFromShownCode: Bool

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - linkLifetime: How long a link lasts; 7 days by default.
    ///   - codeLifetime: How long a code shown on the screen lasts; 5 minutes by default.
    ///   - acceptsRequestsFromShownCode: Whether a request with the code on the screen is accepted at once; false by
    ///     default.
    public init(
        linkLifetime: Duration = .seconds(7 * 24 * 60 * 60),
        codeLifetime: Duration = .seconds(5 * 60),
        acceptsRequestsFromShownCode: Bool = false
    ) {
        self.linkLifetime = max(linkLifetime, Self.minimumLifetime)
        self.codeLifetime = max(codeLifetime, Self.minimumLifetime)
        self.acceptsRequestsFromShownCode = acceptsRequestsFromShownCode
    }
}
