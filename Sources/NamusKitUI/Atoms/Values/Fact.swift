import SwiftUI

/// A label and its value: a line of a profile ("Height", "5′ 8″"), of a product's details, or of a price breakdown.
///
/// The app formats the value, so a height, a date or an amount reads in the person's locale, and decides whether the
/// person may see it yet. A fact they may not see yet is concealed: the kit shows its label with the value hidden,
/// and a concealed fact holds no value at all, so what's hidden never reaches the phone until it's allowed.
///
/// ```swift
/// Fact(id: "height", label: Text("Height"), value: .shown(Text(height, format: .measurement(width: .narrow))))
/// Fact(id: "income", label: Text("Income"), value: canSeeIncome ? .shown(Text(verbatim: incomeBand)) : .concealed)
/// ```
public struct Fact: Sendable, Equatable, Identifiable {
    /// A fact's value, as the person viewing may see it.
    public enum Value: Sendable, Equatable {
        /// A value the person may see, formatted by the app.
        case shown(Text)
        /// A value the person may not see yet. It carries nothing: the app keeps the value off the phone.
        case concealed
    }

    /// The fact's identifier, unique among the facts shown together.
    public var id: String
    /// What the value is, such as "Height".
    public var label: Text
    /// The value, shown or concealed.
    public var value: Value

    /// Creates a fact.
    ///
    /// - Parameters:
    ///   - id: The fact's identifier, unique among the facts shown together.
    ///   - label: What the value is.
    ///   - value: The value formatted by the app, or concealed while the person may not see it.
    public init(id: String, label: Text, value: Value) {
        self.id = id
        self.label = label
        self.value = value
    }
}
