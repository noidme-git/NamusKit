import SwiftUI

/// One step of a process, as a step bar or a timeline shows it: an order placed, a form's second page, a profile's
/// verification.
///
/// ```swift
/// ProgressStep(id: "packed", title: Text("Packed"), date: packedDate, status: .complete)
/// ```
public struct ProgressStep: Sendable, Equatable, Identifiable {
    /// Where a step is in its process.
    public enum Status: Sendable, Hashable, CaseIterable {
        /// Not reached yet.
        case upcoming
        /// The step the process is at now.
        case current
        /// Done.
        case complete
        /// Tried, and it went wrong: a failed payment, a returned parcel, a rejected document.
        case failed
    }

    /// The step's identifier, unique in its process.
    public var id: String
    /// What the step is called, such as "Shipped".
    public var title: Text
    /// More about the step, such as where a parcel was scanned; nil for none.
    public var detail: Text?
    /// When the step happened, or is expected to; nil when there's no date to show.
    public var date: Date?
    /// Where the step is in its process.
    public var status: Status

    /// Creates a step.
    ///
    /// - Parameters:
    ///   - id: The step's identifier, unique in its process.
    ///   - title: What the step is called.
    ///   - detail: More about the step; none by default.
    ///   - date: When it happened or is expected; none by default.
    ///   - status: Where the step is in its process.
    public init(id: String, title: Text, detail: Text? = nil, date: Date? = nil, status: Status) {
        self.id = id
        self.title = title
        self.detail = detail
        self.date = date
        self.status = status
    }
}
