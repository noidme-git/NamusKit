import NamusKitCore
import NamusKitUI

// How the kit's values read in its logs. None carries personal data, but a custom step's identifier is the app's
// own text, so it's written redacted, as every label an app passes in is.

extension LogMessage.StringInterpolation {
    /// Appends a step: its identifier, such as `permission.location`, or `custom` and a redacted token for a step of
    /// the app's own.
    mutating func appendInterpolation(step: OnboardingStep) {
        if case .custom(let name) = step {
            appendLiteral("custom ")
            appendInterpolation(redacted: name)
        } else {
            appendInterpolation(public: step.id)
        }
    }

    /// Appends a permission's name, such as `notifications`.
    mutating func appendInterpolation(permission: Permission) {
        appendInterpolation(public: permission.rawValue)
    }

    /// Appends a status's name, such as `notDetermined`.
    mutating func appendInterpolation(status: PermissionStatus) {
        let name = switch status {
        case .notDetermined: "notDetermined"
        case .authorized: "authorized"
        case .limited: "limited"
        case .denied: "denied"
        case .restricted: "restricted"
        }
        appendInterpolation(public: name)
    }
}
