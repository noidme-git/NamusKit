import Foundation

extension SettingsError {
    /// What a screen shows the person, beside the setting or in an alert, in their language: "Use at most 20
    /// characters.", "This file isn't a settings backup, or it's damaged."
    public var message: LocalizedStringResource {
        switch self {
        case .unknownKey, .holdsNoValue, .notAnAction:
            LocalizedStringResource(
                "This setting isn't available.",
                bundle: #bundle,
                comment: "A settings screen asked for a setting the app doesn't have, or used it in a way it can't be."
            )
        case .typeMismatch:
            LocalizedStringResource(
                "This value doesn't fit this setting.",
                bundle: #bundle,
                comment: "A setting was given a value of the wrong kind, such as text for a switch."
            )
        case .outOfRange:
            LocalizedStringResource(
                "This number is out of range.",
                bundle: #bundle,
                comment: "A number setting was given a number below its lowest or above its highest."
            )
        case .unknownOption:
            LocalizedStringResource(
                "This option isn't available.",
                bundle: #bundle,
                comment: "A choice setting was given an option it doesn't offer."
            )
        case .tooLong(_, let maximumLength):
            LocalizedStringResource(
                "Use at most \(maximumLength) characters.",
                bundle: #bundle,
                comment: "Under a text setting whose text is too long. The parameter is the most characters allowed."
            )
        case .empty:
            LocalizedStringResource(
                "This can't be empty.",
                bundle: #bundle,
                comment: "Under a text setting that needs some text, when the person left it empty."
            )
        case .unreadableExport:
            LocalizedStringResource(
                "This file isn't a settings backup, or it's damaged.",
                bundle: #bundle,
                comment: "The person chose a file to import settings from that isn't a settings backup."
            )
        case .unsupportedFormat:
            LocalizedStringResource(
                "This settings backup is from a newer version. Update the app to use it.",
                bundle: #bundle,
                comment: "The person chose a settings backup made by a newer version of the app."
            )
        }
    }
}
