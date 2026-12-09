import NamusKitPlaces
import NamusKitUI

/// The location permission, read and asked for through NamusKitPlaces' `Locator`.
///
/// ```swift
/// let locator = Locator(source: SystemLocationSource(log: log), log: log)
/// let location = LocationPermission(locator: locator)
/// ```
///
/// Onboarding asks for access while the app is in use, as Apple recommends: an app that needs access at any time, such
/// as for geofences, asks for it later, when the person turns on the feature that needs it. Access with Precise
/// Location off reads as ``PermissionStatus/limited``. The locator writes the ask and the answer to its own log,
/// under "places".
public struct LocationPermission: PermissionSource {
    /// ``Permission/location``.
    public var permission: Permission { .location }

    private let locator: Locator
    private let scope: LocationAuthorization.Scope

    /// Creates the source.
    ///
    /// - Parameters:
    ///   - locator: The app's locator.
    ///   - scope: When the app asks to have the location: while it's in use by default. Asking for always access
    ///     before the person has answered shows the while-in-use prompt first, as the system does.
    public init(locator: Locator, scope: LocationAuthorization.Scope = .whileInUse) {
        self.locator = locator
        self.scope = scope
    }

    /// Whether the person lets the app know where the device is now.
    public var status: PermissionStatus {
        get async {
            PermissionStatus(await locator.authorization)
        }
    }

    /// Asks the person to let the app have their location, if the system can still ask. Never throws.
    public func request() async throws -> PermissionStatus {
        PermissionStatus(await locator.requestAuthorization(scope))
    }
}
