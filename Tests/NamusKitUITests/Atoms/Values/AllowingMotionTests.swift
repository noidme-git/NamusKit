import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The settings that hold moving content still, as the places that draw a test's view state them: Reduce Motion off
/// and no VoiceOver or Switch Control, over whatever the Mac has on, and a test's own setting below still winning.
@MainActor
struct AllowingMotionTests {
    /// A hosted runner held motion: a carousel drawn there showed no Pause button, which only Reduce Motion, VoiceOver
    /// or Switch Control takes away. The settings set above stand for the Mac's.
    @Test("Allowing motion turns off Reduce Motion and assistive technology on above it, as on a Mac that has them on")
    func overridesTheMac() {
        let read = MotionRead()
        _ = Stage(
            MotionProbe(read: read)
                .allowingMotion()
                .environment(\._accessibilityReduceMotion, true)
                .environment(\.assistiveTechnologyOverride, true)
        )
        #expect(read.reducesMotion == false)
        #expect(read.isAssistiveTechnologyRunning == false)
    }

    @Test("A test's own setting, on its view below, wins")
    func ownSettingWins() {
        let read = MotionRead()
        _ = Stage(
            MotionProbe(read: read)
                .environment(\._accessibilityReduceMotion, true)
                .environment(\.assistiveTechnologyOverride, true)
                .allowingMotion()
        )
        #expect(read.reducesMotion == true)
        #expect(read.isAssistiveTechnologyRunning == true)
    }

    #if os(macOS)
    @Test("A view in a window allows motion, stating it rather than leaving it to the Mac")
    func windowAllowsMotion() {
        let read = MotionRead()
        let window = WindowedView(MotionProbe(read: read))
        defer { window.close() }
        #expect(read.reducesMotion == false)
        #expect(read.statedAssistiveTechnology == false, "stated off, not left to the system")
    }
    #endif
}

/// What a probe view last read of the settings that hold motion.
@MainActor
private final class MotionRead {
    var reducesMotion: Bool?
    var isAssistiveTechnologyRunning: Bool?
    var statedAssistiveTechnology: Bool?
}

/// Reads the settings as the kit's views do: Reduce Motion through the resolved theme, VoiceOver and Switch Control
/// through their probe, and what a test stated for those.
private struct MotionProbe: View {
    let read: MotionRead

    @Environment(\.resolvedTheme) private var theme
    @AssistiveTechnologyRunning private var isAssistiveTechnologyRunning
    @Environment(\.assistiveTechnologyOverride) private var stated

    var body: some View {
        Text(verbatim: record())
    }

    /// Records what the view read, and returns its text.
    private func record() -> String {
        read.reducesMotion = theme.settings.reducesMotion
        read.isAssistiveTechnologyRunning = isAssistiveTechnologyRunning
        read.statedAssistiveTechnology = stated
        return "Probe"
    }
}
