import NamusKitUI

/// Where one permission's status comes from, and how to ask the person for it.
///
/// The kit connects each ``Permission`` to the kit that needs it: ``NotificationPermissionSource`` asks through
/// NamusKitNotifications' `Notifier`, ``LocationPermissionSource`` through NamusKitPlaces' `Locator`, and
/// ``SystemContactsPermissionSource`` through Apple's Contacts framework. ``ScriptedPermissionSource`` stands in for
/// any of them in tests and previews.
///
/// Each method does what the system does, and nothing more: an ``OnboardingModel`` decides when to ask.
public protocol PermissionSource: Sendable {
    /// The permission this source reads and asks for.
    var permission: Permission { get }

    /// The permission's status now.
    var status: PermissionStatus { get async }

    /// Shows the system's prompt for the permission, if the system can still show it, and returns the status after
    /// the person answers. When the system can't ask, because the person has answered already, it returns the status
    /// at once.
    ///
    /// - Throws: An error of the framework behind the source when the system couldn't ask, such as
    ///   NamusKitNotifications' `NotificationError.notAllowed`.
    func request() async throws -> PermissionStatus
}
