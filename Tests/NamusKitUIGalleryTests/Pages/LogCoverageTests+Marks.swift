import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the samples of the marks, placeholders and card surface button writes, as ``duty(of:)`` asks; the
    /// gallery draws these samples with `MarkSampleView`.
    static func markDuty(of sample: MarkSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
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
        case .viewfinderFrame, .viewfinderFrameChosen:
            .silent(.viewfinderFrame)
        case .swipeStamp:
            .silent(.swipeStamp)
        case .imagePlaceholder:
            .silent(.imagePlaceholder)
        case .skeletonBlock, .skeleton:
            .silent(.skeleton)
        case .cardSurfaceButton, .cardSurfaceButtonDisabled:
            .silent(.cardSurfaceButtonStyle)
        }
    }

    /// Draws a ``VerificationBadge`` and runs its explain action for a kit kind and a custom one, and returns what it
    /// writes.
    static func driveVerificationBadge(_ log: Log) -> [Written] {
        let custom = VerificationKind.custom(id: appText, title: Text(verbatim: appText), systemImage: appText)
        let badge = VerificationBadge(custom, showsCaption: true) {}
        // Drawing it writes nothing; a tap goes through the seam its action calls.
        _ = Stage(badge.log(log))
        VerificationBadge(.photo) {}.explain(log: log)
        badge.explain(log: log)
        return [
            Written(.info, "explainTapped kind=photo"),
            Written(.info, "explainTapped kind=custom id=<redacted>")
        ]
    }
}
