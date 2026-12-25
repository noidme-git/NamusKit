import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a video's stand-in under `autoplaysWhenVisible(_:)`, which holds it as it appears and lets it play as
    /// SwiftUI reports it in view, as SwiftUI does off screen; then hands out the rest of its decisions through the
    /// state its view keeps, as a setting and the person change them; then takes it away, which holds it again.
    /// Returns what it writes. It's held until it goes: on iOS a view let go of disappears, and writes so.
    static func driveAutoplay(_ log: Log) -> [Written] {
        func video(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                Text(verbatim: appText)
                    .autoplaysWhenVisible(.constant(false))
                    .environment(\.autoplayDeviceSettings, .fixed(allowing: true))
            }
            .log(log)
        }
        let stage = Stage(video(isShown: true))
        let events = AutoplayEvents(log: log)
        var state = AutoplayState()
        state.isShown = true
        state.isReportedInView = true
        _ = state.decide(events: events)
        state.deviceAllows = true
        _ = state.decide(events: events)
        state.bindingChanged(to: true)
        // The person pauses it with the app's player.
        state.bindingChanged(to: false)
        _ = state.decide(events: events)
        stage.show(video(isShown: false))
        return [
            Written(.debug, "allowed isOn=false reason=outOfView"),
            Written(.debug, "allowed isOn=true"),
            Written(.debug, "allowed isOn=false reason=settings"),
            Written(.debug, "allowed isOn=true"),
            Written(.debug, "allowed isOn=false reason=pausedByPerson"),
            Written(.debug, "allowed isOn=false reason=outOfView")
        ]
    }
}
