import SwiftUI

extension NumberPadLook {
    /// The name of the biometrics key for `biometry`.
    static func biometricsWords(_ biometry: NumberPad.Biometry) -> LocalizedStringResource {
        switch biometry {
        case .faceID:
            LocalizedStringResource(
                "Use Face ID",
                bundle: #bundle,
                comment: """
                    The name of the key on a passcode pad that unlocks with Face ID instead. Face ID is Apple's name.
                    """
            )
        case .touchID:
            LocalizedStringResource(
                "Use Touch ID",
                bundle: #bundle,
                comment: """
                    The name of the key on a passcode pad that unlocks with Touch ID instead. Touch ID is Apple's name.
                    """
            )
        case .opticID:
            LocalizedStringResource(
                "Use Optic ID",
                bundle: #bundle,
                comment: """
                    The name of the key on a passcode pad that unlocks with Optic ID instead. Optic ID is Apple's name.
                    """
            )
        }
    }

    /// "2 of 6 digits entered".
    static func enteredWords(_ count: Int, of length: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) of \(length) digits entered",
            bundle: #bundle,
            comment: """
                VoiceOver's value for the dots above a passcode pad: how many digits of the passcode are entered, such \
                as 2 of 6 digits entered. Translators may put the numbers in the order the language reads them. The \
                one form is for a single digit entered.
                """
        )
    }

    /// "Passcode": VoiceOver's name for the dots.
    static var passcodeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Passcode",
            bundle: #bundle,
            comment: "VoiceOver's name for the dots above a passcode pad, which fill as digits are entered."
        )
    }

    /// "Delete digit": the delete key's name.
    static var deleteWords: LocalizedStringResource {
        LocalizedStringResource(
            "Delete digit",
            bundle: #bundle,
            comment: "The name of the key on a passcode pad that deletes the last digit entered."
        )
    }

    /// "Passcode not accepted": announced when the app refuses a code.
    static var notAcceptedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Passcode not accepted",
            bundle: #bundle,
            comment: "Announced by VoiceOver when the passcode entered on a passcode pad is wrong."
        )
    }

    /// "Too many attempts": shown and announced while the pad is locked.
    static var tooManyAttemptsWords: LocalizedStringResource {
        LocalizedStringResource(
            "Too many attempts",
            bundle: #bundle,
            comment: """
                Above a countdown on a passcode pad, and announced by VoiceOver: after too many wrong passcodes, the \
                pad is locked for a while.
                """
        )
    }

    /// "Try again in": before the countdown to the end of a lockout, and its name for VoiceOver.
    static var tryAgainInWords: LocalizedStringResource {
        LocalizedStringResource(
            "Try again in",
            bundle: #bundle,
            comment: """
                Before a countdown on a locked passcode pad, and VoiceOver's name for that countdown: the time left \
                until people may enter a passcode again, such as Try again in 4:59.
                """
        )
    }

    /// "Try again now": announced as the lockout ends and the keys come back.
    static var tryAgainNowWords: LocalizedStringResource {
        LocalizedStringResource(
            "Try again now",
            bundle: #bundle,
            comment: """
                Announced by VoiceOver when a passcode pad's lockout after too many wrong passcodes ends: people may \
                enter a passcode again.
                """
        )
    }
}
