/// What an app knows of how a private key has been handled, which a key backed up with a passphrase carries in the
/// clear: NIP-49's key security byte.
///
/// A backup is bound to it, so it can't be changed without the backup failing to open. Say only what the app knows:
/// ``untracked`` unless it keeps track of where the key has been.
public enum KeySecurity: UInt8, Sendable, Hashable, CaseIterable {
    /// The key is known to have been handled insecurely, such as kept or copied without encryption: 0.
    case handledInsecurely = 0

    /// The key isn't known to have been handled insecurely: 1. Say so only when the app keeps track, and the key has
    /// never left its secret store unencrypted.
    case notKnownInsecure = 1

    /// The app doesn't keep track of how the key has been handled: 2, the default.
    case untracked = 2
}
