import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the profile samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ProfileSampleView`.
    static func profileDuty(of sample: ProfileSample) -> Duty {
        switch sample {
        case .requestActionBarNotSent, .requestActionBarReceived, .requestActionBarSent, .requestActionBarAccepted:
            .writes(.requestActionBar)
        }
    }

    /// Draws a ``RequestActionBar`` for a request received, which writes where it stands, then taps Accept through
    /// the seam its button calls, and returns what it writes. Performing is async, so its tests drive the run and a
    /// failure.
    static func driveRequestActionBar(_ log: Log) -> [Written] {
        _ = Stage(RequestActionBar(status: .received) { _ in }.frame(width: 360).log(log))
        _ = RequestActionBarLook.tap(.accept, events: RequestActionBarEvents(log: log))
        return [Written(.debug, "status status=received"), Written(.info, "tapped action=accept")]
    }
}
