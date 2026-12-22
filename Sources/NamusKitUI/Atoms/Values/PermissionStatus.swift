/// What a person let the app use, such as the camera, their photos, contacts or location, as the app last read it
/// from the system.
///
/// Each of Apple's frameworks has its own status type, so the app maps its own into this one before a permission
/// screen shows it. NamusKitNotifications' `NotificationAuthorization` maps `notDetermined`, `denied` and
/// `authorized` to the cases of the same names, and `provisional`, which delivers quietly, to ``limited``.
///
/// ```swift
/// let status: PermissionStatus = switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
/// case .notDetermined: .notDetermined
/// case .authorized: .authorized
/// case .limited: .limited
/// case .denied: .denied
/// case .restricted: .restricted
/// @unknown default: .denied
/// }
/// ```
public enum PermissionStatus: Sendable, Hashable, CaseIterable {
    /// The app hasn't asked yet. The system asks once; after that, only the Settings app changes the answer.
    case notDetermined
    /// The person allowed it.
    case authorized
    /// The person allowed part of it, such as some of their photos, or quiet notifications.
    case limited
    /// The person said no, or turned it off in Settings.
    case denied
    /// Something else, such as Screen Time or a device's management, doesn't allow it, and the person can't change
    /// that.
    case restricted

    /// Whether the app may use it now, in full or in part.
    public var allowsUse: Bool {
        switch self {
        case .authorized, .limited: true
        case .notDetermined, .denied, .restricted: false
        }
    }
}
