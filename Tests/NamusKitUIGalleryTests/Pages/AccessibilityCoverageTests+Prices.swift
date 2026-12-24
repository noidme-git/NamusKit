import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the price text samples: one element, its amount in words; priced by a range or
    /// per period, that reading in words, "From 500 Indian rupees to 800 Indian rupees a month".
    static func priceTextReading(of sample: TextSample) -> Reading {
        guard let pricing = sample.pricing else { return .element(PriceText.accessibility) }
        return .element(PriceFormat.pricingAccessibility(pricing))
    }
}
