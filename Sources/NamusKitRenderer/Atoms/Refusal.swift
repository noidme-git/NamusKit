/// Why the renderer refused to run a capability: something that reaches outside the app, such as opening a link or
/// sending a message.
///
/// The checks run in the order the cases are listed, and the first that fails refuses the call. A refusal runs the
/// action's `catch` with `error.kind` `refused`, or shows the renderer's own "This action isn't available" when the
/// action has none. The log writes the capability's name and the refusal, never its arguments.
public enum Refusal: String, Error, Hashable, Sendable, CaseIterable {
    /// The app's manifest doesn't declare the capability.
    case undeclared
    /// Nothing in this app's binary registers the capability.
    case unregistered
    /// The app's Swift doesn't allow it: it's missing from the ``CapabilityPolicy`` the renderer was given.
    case notAllowed
    /// It needs a person's own action, such as a tap, and the list it's in was started by something else, such as a
    /// screen appearing.
    case notUserAction
    /// An argument has no value, doesn't fit its parameter, or is a sensitive value given to a parameter that doesn't
    /// take one.
    case badArgument
    /// The person declined the system permission it needs.
    case permissionDenied
    /// It runs one call at a time, and one is still running.
    case busy
    /// The renderer doesn't run it in this version, such as an effect a later version brings.
    case unavailable
}
