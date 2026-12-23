import NamusKitListings
import NamusKitUI
import SwiftUI

/// The words the listings kits show that the backend doesn't give: what the fields a listing always has are called,
/// and what each problem with a field says. One value an app passes once, to replace any of them.
///
/// An attribute's name is never asked for: it's the attribute's title, as the backend gives it.
///
/// ```swift
/// let words = ListingWords(
///     fieldName: { field in
///         switch field {
///         case .title: Text("Title")
///         case .price: Text("Price")
///         default: Text("Details")
///         }
///     },
///     problem: { problem in
///         switch problem.kind {
///         case .missing: ValidationMessage("Required", reason: .missing)
///         default: ValidationMessage("Check this", reason: ValidationMessage.Reason(problem.kind))
///         }
///     }
/// )
/// ```
public struct ListingWords: Sendable {
    /// What a field a listing always has is called, as its form labels it: its category, title, details, price,
    /// photos or locality.
    public var fieldName: @Sendable (ListingField) -> Text

    /// What a problem says under its field and in a form's summary, and how to put it right. Give it the reason
    /// ``NamusKitUI/ValidationMessage/Reason/init(_:)`` maps the problem's kind to, so the field marks it as every
    /// field does.
    public var problem: @Sendable (ListingProblem) -> ValidationMessage

    /// Creates the words.
    ///
    /// - Parameters:
    ///   - fieldName: What each field a listing always has is called.
    ///   - problem: What each problem says.
    public init(
        fieldName: @escaping @Sendable (ListingField) -> Text,
        problem: @escaping @Sendable (ListingProblem) -> ValidationMessage
    ) {
        self.fieldName = fieldName
        self.problem = problem
    }
}
