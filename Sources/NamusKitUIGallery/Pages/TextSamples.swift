import NamusKitUI
import SwiftUI

/// The samples of text, prices and counts.
enum TextSample: String, CaseIterable {
    case textRoles
    case textTones
    case icon
    case iconNamed
    case iconOverMedia
    case separator
    case separatorInset
    case priceText
    case priceTextProminent
    case priceTextFree
    case priceTextUnitPrice
    case priceTextRange
    case priceTextPerPeriod
    case priceTextRangePerPeriod
    case originalPriceText
    case originalPriceTextCaption
    case countText
    case countTextCompact
    case countTextNoun
    case countTextAtLeast
    case countdown
    case countdownEndingSoon
    case countdownEnded
    case countdownMinutes
    case countdownDays
    case timestampRelative
    case timestampDate
    case timestampTime
    case arrivalText
    case stockInStock
    case stockLimited
    case stockOutOfStock
    case stockUnavailableHere
    case stockComingSoon
    case stockPreOrder
    case matchHighlight
}

/// One of the samples of text, prices and counts, drawn with the theme above it.
struct TextSampleView: View {
    let sample: TextSample

    @Environment(\.theme) private var theme

    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the dated samples draw the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    /// A day's length, in seconds.
    private static let day: TimeInterval = 24 * 60 * 60

    /// This time tomorrow, which an arrival names as the day after the one it's drawn on.
    private static var tomorrow: Date {
        Date.now.addingTimeInterval(day)
    }

    /// `amount` in rupees.
    private static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    var body: some View {
        switch sample {
        case .textRoles:
            VStack(alignment: .leading) {
                ForEach(TextRole.allCases, id: \.self) { role in
                    Text(verbatim: "\(role)").textRole(role)
                }
            }
        case .textTones:
            VStack(alignment: .leading) {
                ForEach(Tone.allCases, id: \.self) { tone in
                    Text(verbatim: "\(tone)").textRole(.headline).textTone(tone)
                }
            }
        case .icon:
            Icon(systemImage: "chevron.forward", textStyle: .body)
        case .iconNamed:
            Icon(Text(verbatim: "Verified"), systemImage: "checkmark.seal.fill", coloring: .accent, textStyle: .title2)
        case .iconOverMedia:
            MediaBackdrop {
                Icon(systemImage: "play.fill", coloring: .inherited, textStyle: .title2)
                    .padding(theme.spacing.medium)
                    .surface(.overlayOnMedia, in: Circle())
            }
        case .separator:
            Separator()
        case .separatorInset:
            Separator(leadingInset: \.large)
        case .priceText:
            PriceText(Self.rupees(100_000))
        case .priceTextProminent:
            PriceText(Self.rupees(Decimal(49_950) / 100), emphasis: .prominent)
        case .priceTextFree:
            PriceText(Self.rupees(0))
        case .priceTextUnitPrice:
            PriceText(Self.rupees(249), unitPrice: PriceText.UnitPrice(Self.rupees(99), per: Text(verbatim: "100 g")))
        case .priceTextRange, .priceTextPerPeriod, .priceTextRangePerPeriod:
            // From one amount to another, per month, or both: "₹500 – ₹800/month".
            if let pricing = sample.pricing {
                PriceText(pricing)
            }
        case .originalPriceText:
            OriginalPriceText(Self.rupees(999))
        case .originalPriceTextCaption:
            OriginalPriceText(Self.rupees(1_999), caption: Text(verbatim: "MRP"))
        case .countText:
            CountText(1_204)
        case .countTextCompact:
            CountText(1_204, notation: .compact, isParenthesized: true)
        case .countTextNoun:
            CountText(14) { _ in Text(verbatim: "bids") }
        case .countTextAtLeast:
            CountText(1_000, notation: .atLeast)
        case .countdown:
            CountdownSample(secondsLeft: 3 * 60 * 60)
        case .countdownEndingSoon:
            CountdownSample(secondsLeft: 30 * 60)
        case .countdownEnded:
            CountdownSample(secondsLeft: -60)
        case .countdownMinutes:
            CountdownSample(secondsLeft: 200 * 60, style: .minutes)
        case .countdownDays:
            CountdownSample(secondsLeft: 5 * Self.day, warningBelow: .seconds(2 * Self.day), style: .days)
        case .timestampRelative:
            TimestampText(Self.moment)
        case .timestampDate:
            TimestampText(Self.moment, style: .date)
        case .timestampTime:
            TimestampText(Self.moment, style: .time)
        case .arrivalText:
            VStack(alignment: .leading) {
                ArrivalText(Self.tomorrow...Self.tomorrow)
                ArrivalText(Self.moment...Self.moment.addingTimeInterval(2 * Self.day))
            }
        case .stockInStock:
            StockStatusText(.inStock)
        case .stockLimited:
            StockStatusText(.limited(remaining: 3))
        case .stockOutOfStock:
            StockStatusText(.outOfStock)
        case .stockUnavailableHere:
            StockStatusText(.unavailableHere)
        case .stockComingSoon:
            StockStatusText(.comingSoon(on: nil))
        case .stockPreOrder:
            StockStatusText(.preOrder(shipsOn: Self.moment.addingTimeInterval(34 * Self.day)))
        case .matchHighlight:
            MatchHighlightText("Red running shoes", highlights: [0..<3, 12..<14])
        }
    }
}

/// A countdown to an end fixed when it first appears, so it counts down rather than starting again at each update.
private struct CountdownSample: View {
    let secondsLeft: TimeInterval
    var warningBelow = Duration.seconds(3_600)
    var style = CountdownText.Style.clock

    @State private var start = Date.now

    var body: some View {
        CountdownText(
            until: start.addingTimeInterval(secondsLeft),
            endedText: Text(verbatim: "Ended"),
            warningBelow: warningBelow,
            style: style
        )
    }
}

extension TextSample {
    /// How this sample's price is priced: from 500 to 800 Indian rupees, 15,000 a month, or from 500 to 800 a month;
    /// nil for the samples of other components. The one place the gallery and the tests that read it take each
    /// sample's pricing from.
    var pricing: Pricing? {
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        return switch self {
        case .priceTextRange: Pricing(price: rupees(500), highestPrice: rupees(800))
        case .priceTextPerPeriod: Pricing(amount: 15_000, currencyCode: "INR", period: .month)
        case .priceTextRangePerPeriod: Pricing(price: rupees(500), highestPrice: rupees(800), period: .month)
        default: nil
        }
    }
}
