import Contacts
import NamusKitCore
import NamusKitUI

/// The permission to read the device's address book, read and asked for through Apple's Contacts framework.
///
/// "System" marks it as the address book's permission, apart from the people an app keeps for itself, such as
/// NamusKitContacts' contacts, which need none.
///
/// The app's Info.plist needs an `NSContactsUsageDescription`, the sentence the system's prompt shows: without one,
/// the system ends the app as it asks. Access to only the people the person chose reads as
/// ``PermissionStatus/limited``. Settings changes the choice, and so, in the app, does the Contacts framework's access
/// picker, which a feature that reads contacts can offer in context to add more people.
///
/// It writes under "onboarding-ui.contacts": the prompt shown, the answer, a request the system wouldn't prompt for,
/// and a failure to ask.
public struct SystemContactsPermissionSource: PermissionSource {
    /// ``Permission/contacts``.
    public var permission: Permission { .contacts }

    private let log: Log

    /// Creates the source.
    ///
    /// - Parameter log: Where it writes the ask and the answer, under "onboarding-ui.contacts"; nothing by default.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "onboarding-ui.contacts"
        self.log = log
    }

    /// Whether the person lets the app read their address book now.
    public var status: PermissionStatus {
        get async {
            PermissionStatus(CNContactStore.authorizationStatus(for: .contacts))
        }
    }

    /// Asks the person to let the app read their address book, unless they've decided already, in which case it
    /// returns the status without asking.
    ///
    /// The system reports a refusal as an error; this returns it as ``PermissionStatus/denied`` instead.
    ///
    /// - Throws: The Contacts framework's error when the system couldn't ask.
    public func request() async throws -> PermissionStatus {
        let before = await status
        guard before == .notDetermined else {
            log.debug("No contacts prompt to show: access is \(status: before)")
            return before
        }
        log.info("Showing the contacts prompt")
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
