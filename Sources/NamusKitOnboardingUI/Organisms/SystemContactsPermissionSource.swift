import Contacts
import NamusKitCore
import NamusKitUI

/// The permission to read the device's address book, read and asked for through Apple's Contacts framework.
///
/// The app's Info.plist needs an `NSContactsUsageDescription`, the sentence the system's prompt shows: without one,
/// the system ends the app as it asks. Access to only the people the person chose reads as
/// ``PermissionStatus/limited``; they change the choice in Settings.
///
/// It writes under "onboarding-ui.permissions": the ask, the answer, and a failure to ask.
public struct SystemContactsPermission: PermissionSource {
    /// ``Permission/contacts``.
    public var permission: Permission { .contacts }

    private let log: Log

    /// Creates the source.
    ///
    /// - Parameter log: Where it writes the ask and the answer, under "onboarding-ui.permissions"; nothing by
    ///   default.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "onboarding-ui.permissions"
        self.log = log
    }

    /// Whether the person lets the app read their address book now.
    public var status: PermissionStatus {
        get async {
            PermissionStatus(CNContactStore.authorizationStatus(for: .contacts))
        }
    }

    /// Asks the person to let the app read their address book, unless they've decided already.
    ///
    /// The system reports a refusal as an error; this returns it as ``PermissionStatus/denied`` instead.
    ///
    /// - Throws: The Contacts framework's error when the system couldn't ask.
    public func request() async throws -> PermissionStatus {
        log.info("Asking for contacts access")
        do {
            _ = try await CNContactStore().requestAccess(for: .contacts)
        } catch {
            let status = await status
            guard status != .notDetermined else {
                log.error("Couldn't ask for contacts access: \(error)")
                throw error
            }
        }
        let status = await status
        log.notice("Contacts access after asking: \(status: status)")
        return status
    }
}
