/// When an app's traffic goes through Tor, and what happens when Tor can't carry it.
///
/// The default sends traffic through Tor only while the person has asked to hide their network address, and refuses
/// to send it at all while Tor can't carry it: a request fails rather than reveal the address the person asked to
/// hide.
///
/// ```swift
/// let policy = RoutingPolicy(usage: .whenAddressHidden, onFailure: .refuse)
/// ```
public struct RoutingPolicy: Sendable, Hashable {
    /// When traffic goes through Tor.
    public enum Usage: Sendable, Hashable {
        /// Always, whatever the app's settings say.
        case always
        /// Only while the person has asked to hide their network address, such as with a "hide my IP address"
        /// setting; directly otherwise.
        case whenAddressHidden
    }

    /// What happens to traffic that should go through Tor while Tor can't carry it.
    public enum FailureAction: Sendable, Hashable {
        /// It isn't sent: the request fails with Tor's ``TorError``. Nothing reveals the device's address.
        case refuse
        /// It goes directly, revealing the device's address. Never silently: the session comes back as
        /// ``RoutedSession/Path/directAfterTorFailure(_:)``, and the fallback is logged as a warning.
        case useDirectRoute
    }

    /// When traffic goes through Tor.
    public var usage: Usage
    /// What happens when Tor can't carry traffic that should go through it.
    public var onFailure: FailureAction

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - usage: When traffic goes through Tor; only while the address is hidden by default.
    ///   - onFailure: What happens when Tor can't carry it; refused by default.
    public init(usage: Usage = .whenAddressHidden, onFailure: FailureAction = .refuse) {
        self.usage = usage
        self.onFailure = onFailure
    }

    /// Whether traffic goes through Tor now.
    ///
    /// - Parameter isAddressHidden: Whether the person has asked to hide their network address.
    public func usesTor(isAddressHidden: Bool) -> Bool {
        switch usage {
        case .always: true
        case .whenAddressHidden: isAddressHidden
        }
    }
}
