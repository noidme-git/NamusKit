/// When live locations stop besides running out or being stopped, and how long an ended one stays on screen.
///
/// A share always ends when its time runs out, when the person stops it, when they take the app's location permission
/// away, or when the system stops giving locations. The policy adds the rules an app chooses: whether starting a share
/// with someone already shared with replaces the share or is refused, whether Low Power Mode stops every share, and
/// how long an ended share stays in the model's list, so the screen can say why it ended.
public struct SharingStopPolicy: Sendable, Hashable {
    /// Whether starting a share with someone already shared with stops that share and starts a new one; when false,
    /// the start is refused with ``PlacesUIError/alreadySharing``, and the person extends the share instead.
    public let replacesActiveShare: Bool
    /// Whether every share stops when Low Power Mode comes on.
    public let stopsInLowPowerMode: Bool
    /// How long an ended share stays in the model's list; zero takes it away at once.
    public let endedShareLifetime: Duration

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - replacesActiveShare: Whether a new share with someone already shared with replaces the old one; false by
    ///     default, which refuses it.
    ///   - stopsInLowPowerMode: Whether Low Power Mode stops every share; false by default.
    ///   - endedShareLifetime: How long an ended share stays listed; 30 seconds by default.
    /// - Precondition: `endedShareLifetime` isn't negative.
    public init(
        replacesActiveShare: Bool = false,
        stopsInLowPowerMode: Bool = false,
        endedShareLifetime: Duration = .seconds(30)
    ) {
        precondition(endedShareLifetime >= .zero, "An ended share stays listed for no less than zero.")
        self.replacesActiveShare = replacesActiveShare
        self.stopsInLowPowerMode = stopsInLowPowerMode
        self.endedShareLifetime = endedShareLifetime
    }

    /// The policy the kit's models use unless told otherwise: refuse a second share with one recipient, share on in
    /// Low Power Mode, and list an ended share for 30 seconds.
    public static let standard = SharingStopPolicy()

    /// Whether the shares on should stop as Low Power Mode turns `isOn`.
    public func stopsShares(lowPowerModeOn isOn: Bool) -> Bool {
        isOn && stopsInLowPowerMode
    }
}
