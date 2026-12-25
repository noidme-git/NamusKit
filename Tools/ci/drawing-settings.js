// What a drawn test inherits from the Mac it runs on, unless it states its own: the main display's scale, which a
// drawing at no stated scale takes, and the accessibility settings SwiftUI hands every view, as AppKit reads them.
// The mac job prints them once, so a drawn test that fails on the runner and passes elsewhere can be read against them.
//
//   osascript -l JavaScript Tools/ci/drawing-settings.js
//
// Each setting prints as on or off, or as unknown where AppKit doesn't answer. A print that can't be made says why
// and leaves the job to go on: it's only there to read failures by.

function drawingSettings() {
    ObjC.import("AppKit");
    const workspace = $.NSWorkspace.sharedWorkspace;
    const screen = $.NSScreen.mainScreen;
    const settings = [
        ["Reduce Motion", workspace.accessibilityDisplayShouldReduceMotion],
        ["Reduce Transparency", workspace.accessibilityDisplayShouldReduceTransparency],
        ["Increase Contrast", workspace.accessibilityDisplayShouldIncreaseContrast],
        ["Differentiate Without Color", workspace.accessibilityDisplayShouldDifferentiateWithoutColor],
        ["VoiceOver", workspace.isVoiceOverEnabled],
        ["Switch Control", workspace.isSwitchControlEnabled],
    ];
    const state = isOn => (typeof isOn === "boolean" ? (isOn ? "on" : "off") : "unknown");
    return [`The main display's scale: ${screen.isNil() ? "no display" : screen.backingScaleFactor}`]
        .concat(settings.map(([name, isOn]) => `${name}: ${state(isOn)}`))
        .join("\n");
}

let printed;
try {
    printed = drawingSettings();
} catch (error) {
    printed = `Couldn't read the drawing settings: ${error}`;
}
printed;
