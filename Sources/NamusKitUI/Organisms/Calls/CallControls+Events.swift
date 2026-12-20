import NamusKitCore
import SwiftUI

/// What a call's controls write to the log, under "ui.call-controls": each control tapped, each toggle with what it
/// turns to, each place chosen for the sound by its position, and the controls hiding and showing again. Never the
/// app's words or a place's identifier.
struct CallControlsEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.call-controls"

    /// Events written to `log`, under the call controls' category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped a control that acts once.
    func tapped(_ control: CallControls.Control) {
        log.info("tapped control=\(name: control)")
    }

    /// A person turned a toggle on or off.
    func toggled(_ control: CallControls.Control, isOn: Bool) {
        log.info("toggled control=\(name: control) isOn=\(isOn)")
    }

    /// A person chose the place for the sound at `index` in the audio menu, or one the menu doesn't list.
    func chose(audioOutputAt index: Int?) {
        if let index {
            log.info("audioOutputChosen index=\(index)")
        } else {
            log.info("audioOutputChosen listed=false")
        }
    }

    /// The controls hid, or showed again.
    func changed(isShown: Bool) {
        if isShown {
            log.debug("shown")
        } else {
            log.debug("hidden")
        }
    }
}
