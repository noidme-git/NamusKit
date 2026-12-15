/// Why the renderer refused to run a capability: something that reaches outside the app, such as opening a link or
/// sending a message.
///
/// The checks before a call run in the order the cases from `undeclared` to `busy` are listed, and the first that
/// fails refuses it. The permission's step refuses a call as `notUserAction` too, when its permission was never asked
/// for and no person's action started it, since only a person's action may ask. `unavailable` isn't one step in that
/// order: it refuses a call wherever the renderer finds it can't make it, such as a renderer's own capability whose
/// seam the app didn't give, found before its arguments or its permission are checked, or a permission with no
/// requester to ask.
///
/// A refusal runs the action's `catch` with `error.kind` `refused`, except `permissionDenied`, which reads
/// `permissionDenied` so a definition can tell the permission isn't granted. With no `catch`, the renderer shows its
/// own "This action isn't available", a permission refused before any prompt included, so a tap never ends in
/// silence; only a person who declines the permission prompt the action showed chose the refusal, so then nothing is
/// shown. The log writes the capability's name and the refusal, never its arguments.
public enum Refusal: String, Error, Hashable, Sendable, CaseIterable {
    /// The app's manifest doesn't declare the capability.
    case undeclared
    /// Nothing in this app's binary registers the capability.
    case unregistered
    /// The app's Swift doesn't allow it: it's missing from the ``CapabilityPolicy`` the renderer was given.
    case notAllowed
    /// It needs a person's own action, such as a tap, to run or to ask for its permission, and the list it's in was
    /// started by something else, such as a screen appearing.
    case notUserAction
    /// An argument has no value, doesn't fit its parameter, or names a parameter the capability doesn't have.
    case badArgument
    /// The system permission it needs isn't granted: the person declined it, or something they can't change, such as
    /// Screen Time, doesn't allow it.
    case permissionDenied
    /// It runs one call at a time, and one is still running.
    case busy
    /// The renderer can't make the call: the app gave no seam for it, such as a backend client for `api.send`, a share
    /// sheet for `share.show`, an opener for a link into the app, or a requester to ask for a permission with; or the
    /// app has stopped running.
    case unavailable
}
