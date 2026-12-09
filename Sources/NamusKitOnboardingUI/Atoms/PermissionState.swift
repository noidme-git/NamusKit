import NamusKitUI

/// One permission as a permission screen shows it: which permission, its status as the system reports it, and the one
/// thing the person can do about it there.
///
/// The status is what the system says; the state adds what that means for the screen. It follows Apple's rules for
/// asking. While the system can still ask, the screen explains why the app wants the permission and offers one action,
/// which shows the system's prompt. Once the person has answered, the system never asks again, so after a refusal the
/// screen says how to turn it on in Settings instead. When something else, such as Screen Time, doesn't allow it,
/// there's nothing to offer.
///
/// ```swift
/// switch state.action {
/// case .request?: Button("Continue") { Task { await onboarding.requestPermission() } }
/// case .openSettings?: Button("Open Settings") { openURL(settingsURL) }
/// case nil: EmptyView()
/// }
/// ```
public struct PermissionState: Sendable, Hashable {
    /// The permission.
    public var permission: Permission
    /// Its status, as the app last read it from the system.
    public var status: PermissionStatus

    /// Creates the state of `permission` at `status`.
    public init(permission: Permission, status: PermissionStatus) {
        self.permission = permission
        self.status = status
    }

    /// What a screen can offer the person for this permission now; nil when there's nothing to do.
    ///
    /// - ``Action/request`` while the system can still show its prompt: before the app has asked, and, for
    ///   notifications that arrive quietly, to ask for them in full.
    /// - ``Action/openSettings`` once the person has refused, or allowed only part of it. Settings is the one place
    ///   that changes any answer, so it's what a general screen such as onboarding offers. A feature may also offer
    ///   the framework's own way in context: for contacts shared in part, Contacts' access picker adds more people
    ///   without leaving the app, and for location without Precise Location, Core Location can ask for full accuracy
    ///   for a while.
    /// - nil once the person allowed it, and when something else doesn't allow it and the person can't change that.
    public var action: Action? {
        switch status {
        case .notDetermined: .request
        case .limited: permission == .notifications ? .request : .openSettings
        case .denied: .openSettings
        case .authorized, .restricted: nil
        }
    }

    // Follow-up: this repeats NamusKitUI's `PermissionStatus.allowsUse`, which is internal there. Once the UI kit
    // makes it public, read it from the status and delete this copy.

    /// Whether the app may use the permission now, in full or in part.
    public var allowsUse: Bool {
        switch status {
        case .authorized, .limited: true
        case .notDetermined, .denied, .restricted: false
        }
    }

    /// The one thing a permission screen offers the person.
    public enum Action: Sendable, Hashable, CaseIterable {
        /// Show the system's prompt, after saying why the app asks. The button never says "Allow": the system's
        /// prompt is where the person allows it.
        case request
        /// Open the app's page in Settings, the one place that changes any answer once it's given.
        case openSettings
    }
}
