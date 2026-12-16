/// How people unlock an app that a ``LockTemplate`` covers: with the device's biometrics, such as Face ID, or with the
/// app's passcode.
///
/// The app checks either in its own unlock, which the template runs with the method people chose.
public enum UnlockMethod: Sendable, Hashable, CaseIterable {
    /// The device's biometrics, such as Face ID or Touch ID, as the app asks the system for them.
    case biometrics
    /// The passcode people set in the app, typed on its pad.
    case passcode
}
