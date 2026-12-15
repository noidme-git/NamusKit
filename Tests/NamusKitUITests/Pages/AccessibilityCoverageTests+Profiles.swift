import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the profile samples.
    static func profileReading(of sample: ProfileSample) -> Reading {
        switch sample {
        case .requestActionBarNotSent, .requestActionBarReceived, .requestActionBarSent, .requestActionBarAccepted:
            // Where the request stands and the save toggle first, each its own element; then the buttons.
            .element(RequestActionBarLook.summaryAccessibility)
        }
    }
}
