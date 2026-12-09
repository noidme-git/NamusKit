@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the samples of text, prices and counts writes, as ``duty(of:)`` asks; the gallery draws these
    /// samples with `TextSampleView`.
    static func textDuty(of sample: ComponentSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .textRoles:
            .silent(.textRole)
        case .icon, .iconNamed, .iconOverMedia:
            .silent(.icon)
        case .separator, .separatorInset:
            .silent(.separator)
        case .priceText, .priceTextProminent, .priceTextFree, .priceTextUnitPrice:
            .silent(.priceText)
        case .originalPriceText, .originalPriceTextCaption:
            .silent(.originalPriceText)
        case .countText, .countTextCompact, .countTextNoun:
            .silent(.countText)
        case .countdown, .countdownEndingSoon, .countdownEnded:
            .writes(.countdown)
        case .timestampRelative, .timestampDate, .timestampTime:
            .silent(.timestampText)
        case .stockInStock, .stockLimited, .stockOutOfStock, .stockUnavailableHere:
            .silent(.stockStatusText)
        case .matchHighlight:
            .silent(.matchHighlightText)
        default:
            preconditionFailure("\(sample) isn't one of the samples TextSampleView draws")
        }
    }
}
