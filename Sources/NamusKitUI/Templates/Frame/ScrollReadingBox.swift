import SwiftUI

/// A template's reading of its scroll, kept by reference: a template keeps one in its state, follows each step of the
/// scroll in it without drawing anything, and changes what it draws only as the reading crosses a line it cares about,
/// such as the screen's fold, or keeps it for later, such as where each pane was left.
@MainActor
final class ScrollReadingBox<Value> {
    /// The reading, as the scroll last left it.
    var value: Value

    /// A box holding `value` until the scroll moves it.
    init(_ value: Value) {
        self.value = value
    }
}
