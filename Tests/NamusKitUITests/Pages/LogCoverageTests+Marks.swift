@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the samples of the marks, placeholders and card button writes, as ``duty(of:)`` asks; the gallery
    /// draws these samples with `MarkSampleView`.
    static func markDuty(of sample: ComponentSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .ratingSymbol, .ratingSymbolInput:
            .silent(.ratingSymbol)
        case .indicatorDot:
            .silent(.indicatorDot)
        case .selectionMarkSingle, .selectionMarkMultiple:
            .silent(.selectionMark)
        case .verificationBadge, .verificationBadgeCaptioned:
            .writes(.verificationBadge)
        case .stepMarker, .stepMarkerPlain:
            .silent(.stepMarker)
        case .stepConnector, .stepConnectorVertical:
            .silent(.stepConnector)
        case .swipeStamp:
            .silent(.swipeStamp)
        case .imagePlaceholder:
            .silent(.imagePlaceholder)
        case .skeletonBlock, .skeleton:
            .silent(.skeleton)
        case .cardButton, .cardButtonDisabled:
            .silent(.cardButtonStyle)
        default:
            preconditionFailure("\(sample) isn't one of the samples MarkSampleView draws")
        }
    }
}
