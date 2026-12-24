import SwiftUI

/// A value a test's binding reads and writes, as an app's state would hold it.
@MainActor
package final class HeldValue<Value> {
    /// The value now.
    package var value: Value

    /// Holds `value`.
    package init(_ value: Value) {
        self.value = value
    }

    /// A binding to the value.
    package var binding: Binding<Value> {
        Binding(get: { self.value }, set: { self.value = $0 })
    }
}

/// The toast an app shows, as its state holds it.
@MainActor
package final class ToastShown {
    /// A toast's item, identified by a number.
    package struct Item: Identifiable {
        /// The number the item is known by.
        package let id: Int

        /// The item known by `id`.
        package init(id: Int) {
            self.id = id
        }
    }

    /// The toast shown; nil for none.
    package var item: Item?

    /// No toast shown.
    package init() {}
}
