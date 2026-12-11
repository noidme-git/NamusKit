import SwiftUI

extension CouponFieldLook {
    /// The kit's words for why a code was refused.
    static func words(for reason: CouponField.Rejection) -> LocalizedStringResource {
        switch reason {
        case .invalid:
            LocalizedStringResource(
                "This code isn't valid",
                bundle: #bundle,
                comment: "Under a coupon code field, and announced by VoiceOver: no such code exists."
            )
        case .expired:
            LocalizedStringResource(
                "This code has expired",
                bundle: #bundle,
                comment: "Under a coupon code field, and announced by VoiceOver: the code can no longer be used."
            )
        case .notEligible:
            LocalizedStringResource(
                "This code doesn't apply to this order",
                bundle: #bundle,
                comment: """
                    Under a coupon code field, and announced by VoiceOver: the order or the person doesn't meet the \
                    code's conditions, such as a minimum amount.
                    """
            )
        case .alreadyUsed:
            LocalizedStringResource(
                "This code has already been used",
                bundle: #bundle,
                comment: """
                    Under a coupon code field, and announced by VoiceOver: the code has been used as many times as it \
                    may be.
                    """
            )
        }
    }

    /// "Coupon code": the field's prompt and name unless the app gives its own.
    static var couponCodeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Coupon code",
            bundle: #bundle,
            comment: "The prompt in a field for a coupon or promo code at checkout, and VoiceOver's name for the field."
        )
    }

    /// "Apply": the button that checks and applies the typed code.
    static var applyWords: LocalizedStringResource {
        LocalizedStringResource(
            "Apply",
            bundle: #bundle,
            comment: "The button beside a coupon code field that checks the code and takes its discount off the order."
        )
    }

    /// "Remove", keyed as the coupon field's own: the English alone is used in other senses elsewhere.
    static var removeWords: LocalizedStringResource {
        LocalizedStringResource(
            "coupon-field.remove",
            defaultValue: "Remove",
            bundle: #bundle,
            comment: "The button beside an applied coupon code that takes the code, and its discount, off the order."
        )
    }

    /// "Applied": VoiceOver's word after an applied code.
    static var appliedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Applied",
            bundle: #bundle,
            comment: "VoiceOver's word after a coupon code at checkout: the code is applied to the order."
        )
    }

    /// "Code applied": what VoiceOver announces once the app applies a code.
    static var codeAppliedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Code applied",
            bundle: #bundle,
            comment: "Announced by VoiceOver once a coupon code typed at checkout is applied to the order."
        )
    }

    /// "Couldn't apply the code": shown and announced when the app couldn't check it.
    static var failedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't apply the code",
            bundle: #bundle,
            comment: """
                Under a coupon code field, and announced by VoiceOver: the code couldn't be checked, as when the \
                network fails; people can try again.
                """
        )
    }
}
