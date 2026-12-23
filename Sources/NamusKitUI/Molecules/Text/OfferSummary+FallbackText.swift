import Foundation

/// The message text an offer's step is sent with: the kit's sentence for the step, its amount written as the kit
/// writes a price.
extension OfferSummary {
    /// The message text `step` is sent with, in `locale`: "Offered ₹4,500", "Countered with ₹4,500", "Accepted the
    /// offer of ₹4,500", "Declined the offer" or "Withdrew the offer".
    ///
    /// A chat sends it with the step, as the message's own text, so the other person reads what happened wherever the
    /// step can't be drawn as an offer, such as in a notification, an inbox row or an app that doesn't know the step.
    /// The amount is written as ``PriceText`` writes one, with the currency's symbol and the locale's grouping, as an
    /// amount even where it's zero. Pure value code: it writes nothing to the log.
    ///
    /// ```swift
    /// let text = OfferSummary.fallbackText(for: .counter, price: amount, locale: .current)  // "Countered with ₹4,500"
    /// ```
    ///
    /// - Parameters:
    ///   - step: What the step does.
    ///   - price: The amount it names: the one offered or countered, or the one accepted. Declining and withdrawing
    ///     name none, and leave it out.
    ///   - locale: The sender's locale, which the sentence and the amount are written in.
    /// - Returns: The sentence; nil where the step names an amount, as making, countering and accepting do, and `price`
    ///   is nil.
    public static func fallbackText(for step: Step, price: Price?, locale: Locale) -> String? {
        let amount = price.map { price in
            PriceFormat.shownStyle(for: price).locale(locale).format(PriceFormat.shownAmount(of: price))
        }
        let sentence: LocalizedStringResource? = switch step {
        case .make: amount.map(offered)
        case .counter: amount.map(countered)
        case .accept: amount.map(accepted)
        case .decline: declined
        case .withdraw: withdrew
        }
        guard var sentence else { return nil }
        sentence.locale = locale
        return String(localized: sentence)
    }

    /// "Offered ₹4,500": making an offer of `amount`, already written as a price.
    private static func offered(_ amount: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "Offered \(amount)",
            bundle: #bundle,
            comment: """
                The message text sent to the other person in a conversation when the person offers them an amount for \
                something, such as an item for sale, in the sender's language. The placeholder is the amount, with its \
                currency: Offered ₹4,500.
                """
        )
    }

    /// "Countered with ₹4,500": answering an offer with `amount`, already written as a price.
    private static func countered(_ amount: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "Countered with \(amount)",
            bundle: #bundle,
            comment: """
                The message text sent to the other person in a conversation when the person answers their offer with \
                another amount, in the sender's language. The placeholder is the amount, with its currency: Countered \
                with ₹4,500.
                """
        )
    }

    /// "Accepted the offer of ₹4,500": saying yes to `amount`, already written as a price.
    private static func accepted(_ amount: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "Accepted the offer of \(amount)",
            bundle: #bundle,
            comment: """
                The message text sent to the other person in a conversation when the person accepts their offer, in \
                the sender's language. The placeholder is the amount accepted, with its currency: Accepted the offer \
                of ₹4,500.
                """
        )
    }

    /// "Declined the offer".
    private static let declined = LocalizedStringResource(
        "Declined the offer",
        bundle: #bundle,
        comment: """
            The message text sent to the other person in a conversation when the person declines their offer of an \
            amount, in the sender's language. A neutral sentence: never one that blames or shames.
            """
    )

    /// "Withdrew the offer".
    private static let withdrew = LocalizedStringResource(
        "Withdrew the offer",
        bundle: #bundle,
        comment: """
            The message text sent to the other person in a conversation when the person takes back the offer of an \
            amount they made, before it was answered, in the sender's language.
            """
    )
}
