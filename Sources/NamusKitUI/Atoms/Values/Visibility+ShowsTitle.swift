import SwiftUI

extension Visibility {
    /// Whether a kit control draws its own title under this visibility of labels: under every one but `.hidden`,
    /// which `labelsHidden()` gives, as inside a ``LabelledInput`` or under a heading that already names the control.
    /// The one owner of whether a control draws its title under `labelsHidden()`.
    var showsTitle: Bool {
        self != .hidden
    }
}
