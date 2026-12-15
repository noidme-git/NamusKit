import NamusSyntax

/// A sensitive decision (spec 8.6): the condition of an `if`, or the value or the source a `match` matches, when it
/// is sensitive. A write or an effect that runs only when it says so tells it to where it writes or sends, so it
/// decides the statements and bindings of its block or arm.
struct Decision: Hashable, Sendable {
    /// The file it is in.
    let file: String
    /// The condition, the value or the matched source: a related location of each N0505 it gives.
    let span: SourceSpan
    /// What makes it sensitive.
    let sensitivity: Sensitivity

    /// The related location of an N0505 this decision gives.
    var related: Diagnostic.Related {
        Diagnostic.Related(file: file, location: .span(span), note: "the sensitive decision")
    }
}

/// A statement or a binding that the table of 8.6 refuses under some sensitive decisions: a write of plain state, a
/// call of an endpoint whose backend takes no sensitive value, a link, a value given to a parameter not marked
/// sensitive, or a reload of a source whose request goes where a sensitive value may not.
struct Decided: Hashable, Sendable {
    /// Under which sensitive decisions the table allows it.
    enum Allowance: Hashable, Sendable {
        /// Under none.
        case never
        /// Under a decision made only from this source: its reload or its next page goes back to where its result
        /// came from.
        case onlyFrom(String)
    }

    /// The file it is in.
    let file: String
    /// Its left side, its binding reference or its callee.
    let span: SourceSpan
    /// Under which decisions the table allows it.
    let allowance: Allowance
    /// What would learn what decided it, for the message, such as "the plain state `visits`".
    let learner: String

    /// Whether the table allows it under `decision`.
    func isAllowed(under decision: Decision) -> Bool {
        switch allowance {
        case .never: false
        case .onlyFrom(let source): decision.sensitivity.isMadeOnly(from: source)
        }
    }

    /// The related location of an N0505 that a component call gives it.
    var related: Diagnostic.Related {
        Diagnostic.Related(file: file, location: .span(span), note: "decided here")
    }
}
