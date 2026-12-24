import Foundation
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the stock statuses the gallery draws: its words, which say the status its
    /// colour shows, then the full day, where it names one; nil for a sample that isn't a stock status.
    static func stockReading(of sample: TextSample) -> Reading {
        let status: StockStatus? = switch sample {
        case .stockInStock: .inStock
        case .stockLimited: .limited(remaining: 3)
        case .stockOutOfStock: .outOfStock
        case .stockUnavailableHere: .unavailableHere
        case .stockComingSoon: .comingSoon(on: nil)
        case .stockPreOrder: .preOrder(shipsOn: moment.addingTimeInterval(34 * 24 * 60 * 60))
        default: nil
        }
        guard let status else {
            Issue.record("\(sample) isn't a stock status")
            return .system("Not a stock status")
        }
        let india = Locale(identifier: "en_IN")
        return .element(StockPhrase(status).accessibility(calendar: calendar, timeZone: utc, locale: india))
    }
}
