import NamusKitPlaces
import NamusKitPlacesUI
import NamusKitUI

/// The location permission, read and asked for through NamusKitPlaces' `Locator`.
///
/// ```swift
/// let locator = Locator(source: SystemLocationSource(log: log), log: log)
/// let location = LocationPermissionSource(locator: locator)
/// ```
///
/// Onboarding asks for access while the app is in use, as Apple recommends, and only that: access while in use reads
/// as ``PermissionStatus/authorized``, so the step is done once the person allows it. An app that needs access at any
/// time, such as for geofences, asks the `Locator` for always access later, when the person turns on the feature that
/// needs it. Access with Precise Location off reads as ``PermissionStatus/limited``, and Location Services turned off
/// for the whole device as ``PermissionStatus/restricted``. The locator writes the ask and the answer to its own log,
/// under "places".
public struct LocationPermissionSource: PermissionSource {
    /// ``Permission/location``.
    public var permission: Permission { .location }

    private let locator: Locator

    /// Creates the source.
    ///
    /// - Parameter locator: The app's locator.
    public init(locator: Locator) {
        self.locator = locator
    }

    /// Whether the person lets the app know where the device is now.
    public var status: PermissionStatus {
        get async {
            PermissionStatus(await locator.authorization)
        }
    }

    /// Asks the person to let the app have their location while it's in use, if the system can still ask. Never
    /// throws.
    public func request() async throws -> PermissionStatus {
        PermissionStatus(await locator.requestAuthorization(.whileInUse))
    }
}
