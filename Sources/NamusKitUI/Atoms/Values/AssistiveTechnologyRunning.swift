import SwiftUI

/// Whether VoiceOver or Switch Control runs where a view is: what content that moves on by itself waits for, so a
/// person using either has time to hear it and to reach its controls before it changes.
///
/// The one probe such a view reads them through: the system's settings, unless a test states its own through
/// `\.assistiveTechnologyOverride`, which it can't do for the system's values themselves.
///
/// ```swift
/// @AssistiveTechnologyRunning private var isAssistiveTechnologyRunning
///
/// .onChange(of: isAssistiveTechnologyRunning, initial: true) { _, isRunning in ... }
/// ```
@propertyWrapper
struct AssistiveTechnologyRunning: DynamicProperty {
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlRunning
    @Environment(\.assistiveTechnologyOverride) private var stated

    /// The system's settings, as the environment holds them.
    init() {}

    /// Whether VoiceOver or Switch Control runs: as a test states it, else as the system says.
    var wrappedValue: Bool {
        stated ?? (isVoiceOverRunning || isSwitchControlRunning)
    }
}

extension EnvironmentValues {
    /// Whether VoiceOver or Switch Control runs, as a test states it for the views below; nil, the default, leaves it
    /// to the system's settings. The package's test seams state it, so a drawn view never takes the Mac's.
    @Entry package var assistiveTechnologyOverride: Bool?
}
