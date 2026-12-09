import NamusKitUI

/// One permission as a permission screen shows it: which permission, its status, and the one thing the person can do
/// about it there.
///
/// It follows Apple's rules for asking. While the system can still ask, the screen explains why the app wants the
/// permission and offers one action, which shows the system's prompt. Once the person has answered, the system never
/// asks again, so after a refusal the screen says how to turn it on in Settings instead. When something else, such as
/// Screen Time, doesn't allow it, there's nothing to offer.
///
/// ```swift
/// switch ask.action {
/// case .request?: Button("Continue") { Task { await onboarding.requestPermission() } }
/// case .openSettings?: Button("Open Settings") { openURL(settingsURL) }
/// case nil: EmptyView()
/// }
/// ```
public struct PermissionAsk: Sendable, Hashable {
    /// The permission.
    public var permission: Permission
    /// Its status, as the app last read it from the system.
    public var status: PermissionStatus

    /// Creates an ask.
    public init(permission: Permission, status: PermissionStatus) {
        self.permission = permission
        self.status = status
    }

    /// What a screen can offer the person for this permission now; nil when there's nothing to do.
    ///
    /// - ``Action/request`` while the system can still show its prompt: before the app has asked, and, for
    ///   notifications that arrive quietly, to ask for them in full.
    /// - ``Action/openSettings`` once the person has refused, or allowed only part of it, which only Settings changes.
    /// - nil once the person allowed it, and when something else doesn't allow it and the person can't change that.
    public var action: Action? {
        switch status {
        case .notDetermined: .request
        case .limited: permission == .notifications ? .request : .openSettings
        case .denied: .openSettings
        case .authorized, .restricted: nil
        }
    }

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
        /// Open the app's page in Settings, the only place that changes the answer once it's given.
        case openSettings
    }
}
