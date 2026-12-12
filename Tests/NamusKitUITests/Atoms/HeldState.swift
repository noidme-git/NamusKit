import SwiftUI

/// A value a test's binding reads and writes, as an app's state would hold it.
@MainActor
final class HeldValue<Value> {
    /// The value now.
    var value: Value

    /// Holds `value`.
    init(_ value: Value) {
        self.value = value
    }

    /// A binding to the value.
    var binding: Binding<Value> {
        Binding(get: { self.value }, set: { self.value = $0 })
    }
}

/// The toast an app shows, as its state holds it.
@MainActor
final class ToastShown {
    /// A toast's item, identified by a number.
    struct Item: Identifiable {
        let id: Int
    }

    /// The toast shown; nil for none.
    var item: Item?
}
