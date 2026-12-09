import SwiftUI

/// A label and its value: a line of a profile ("Height", "5′ 8″"), of a product's details, or of a price breakdown.
///
/// The app formats the value, so a height, a date or an amount reads in the person's locale, and says whether the
/// person may see it yet. A concealed fact shows its label with the value hidden; the value must still be one the app
/// is allowed to put on the phone.
///
/// ```swift
/// Fact(id: "height", label: Text("Height"), value: Text(height, format: .measurement(width: .narrow)))
/// Fact(id: "income", label: Text("Income"), value: Text(verbatim: incomeBand), isConcealed: !canSeeIncome)
/// ```
public struct Fact: Sendable, Equatable, Identifiable {
    /// The fact's identifier, unique among the facts shown together.
    public var id: String
    /// What the value is, such as "Height".
    public var label: Text
    /// The value, formatted by the app.
    public var value: Text
    /// Whether the value is hidden until the person is allowed to see it.
    public var isConcealed: Bool

    /// Creates a fact.
    ///
    /// - Parameters:
    ///   - id: The fact's identifier, unique among the facts shown together.
    ///   - label: What the value is.
    ///   - value: The value, formatted by the app.
    ///   - isConcealed: Whether the value is hidden; false by default.
    public init(id: String, label: Text, value: Text, isConcealed: Bool = false) {
        self.id = id
        self.label = label
        self.value = value
        self.isConcealed = isConcealed
    }
}
