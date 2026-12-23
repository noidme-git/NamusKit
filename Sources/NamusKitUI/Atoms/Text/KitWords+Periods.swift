import SwiftUI

/// The kit's words for an amount paid each hour, day, week, month or year: "₹15,000/month", as a price per period
/// shows; and "₹1,250 a month", as an instalment's payment shows and VoiceOver reads a price per period, "From 500
/// rupees to 800 rupees a month". Each is declared here once, so it keeps one entry in the kit's catalogue.
extension KitWords {
    /// "₹15,000/month": `amounts`, an amount or a range of them, as a price per `period` shows them.
    static func pricePerPeriod(_ amounts: Text, _ period: Pricing.Period) -> Text {
        switch period {
        case .hour:
            Text(
                "\(amounts)/hour",
                bundle: #bundle,
                comment: "A price per hour, after an amount or a range: ₹500/hour."
            )
        case .day:
            Text(
                "\(amounts)/day",
                bundle: #bundle,
                comment: "A price per day, after an amount or a range: ₹1,200/day."
            )
        case .week:
            Text(
                "\(amounts)/week",
                bundle: #bundle,
                comment: "A price per week, after an amount or a range: ₹3,000/week."
            )
        case .month:
            Text(
                "\(amounts)/month",
                bundle: #bundle,
                comment: "A price per month, after an amount or a range: ₹15,000/month or ₹500 – ₹800/month."
            )
        case .year:
            Text(
                "\(amounts)/year",
                bundle: #bundle,
                comment: "A price per year, after an amount or a range: ₹1,20,000/year."
            )
        }
    }

    /// "₹1,250 a month", "15,000 rupees a month": `amount`, already written in the reader's locale, or a range of
    /// amounts in words, paid each `period`: as an instalment's payment shows, a plan's yearly rate shows ("15% a
    /// year"), and VoiceOver reads a price per period.
    static func amountEachPeriod(_ amount: String, _ period: Pricing.Period) -> LocalizedStringResource {
        switch period {
        case .hour:
            LocalizedStringResource(
                "\(amount) an hour",
                bundle: #bundle,
                comment: """
                    VoiceOver's reading of a price per hour, after the amount or a range of amounts in words: 500 \
                    rupees an hour, or From 500 rupees to 800 rupees an hour.
                    """
            )
        case .day:
            LocalizedStringResource(
                "\(amount) a day",
                bundle: #bundle,
                comment: """
                    VoiceOver's reading of a price per day, after the amount or a range of amounts in words: 1,200 \
                    rupees a day, or From 1,000 rupees to 1,500 rupees a day.
                    """
            )
        case .week:
            LocalizedStringResource(
                "\(amount) a week",
                bundle: #bundle,
                comment: """
                    VoiceOver's reading of a price per week, after the amount or a range of amounts in words: 3,000 \
                    rupees a week, or From 2,000 rupees to 3,000 rupees a week.
                    """
            )
        case .month:
            LocalizedStringResource(
                "\(amount) a month",
                bundle: #bundle,
                comment: """
                    An amount each month, after it: an instalment, a rent or a salary, such as ₹1,250 a month; and \
                    VoiceOver's reading of a price per month, such as From 500 rupees to 800 rupees a month.
                    """
            )
        case .year:
            LocalizedStringResource(
                "\(amount) a year",
                bundle: #bundle,
                comment: """
                    An amount or a rate each year, after it: a plan's yearly interest rate, such as 15% a year; and \
                    VoiceOver's reading of a price per year, such as 1,20,000 rupees a year.
                    """
            )
        }
    }
}
