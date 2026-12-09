import NamusKitCore
import SwiftUI

/// What one of the kit's toggle styles writes to the log, under its component's category: a tap, through
/// ``toggle(_:)``, and each change of its value. Never the toggle's label.
struct ToggleEvents {
    private let log: Log

    /// Events written to `log`, under `component`'s category, such as the chip's or the symbol toggle's.
    init(log: Log, component: LoggingComponent) {
        self.log = log.component(component)
    }

    /// What a tap does: writes the value it turns to, then turns `isOn` over.
    func toggle(_ isOn: Binding<Bool>) {
        toggled(isOn: !isOn.wrappedValue)
        isOn.wrappedValue.toggle()
    }

    /// A person tapped the toggle, turning it on or off.
    func toggled(isOn: Bool) {
        log.info("toggled isOn=\(isOn)")
    }

    /// The toggle's value changed, by a person or by the app.
    func changed(isOn: Bool) {
        log.debug("changed isOn=\(isOn)")
    }
}
