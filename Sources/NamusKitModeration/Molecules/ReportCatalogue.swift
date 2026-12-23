/// The reasons an operator lets people report for, which the app shows and every ``Report`` names one of.
///
/// Every word in it is the operator's or the app's: the kit ships none. Pure value code: it doesn't log.
public struct ReportCatalogue: Sendable, Hashable {
    /// The reasons people may choose from, in the operator's order.
    public var reasons: [Reason]

    /// Creates a catalogue.
    ///
    /// - Parameter reasons: The reasons people may choose from, in the operator's order.
    public init(reasons: [Reason]) {
        self.reasons = reasons
    }
}

extension ReportCatalogue {
    /// A reason people may report for.
    public struct Reason: Sendable, Hashable, Identifiable {
        /// The reason's identifier, which a report names.
        public var id: ID
        /// The reason's title, in the person's language, as the operator or the app gives it.
        public var title: String

        /// Creates a reason.
        ///
        /// - Parameters:
        ///   - id: Its identifier.
        ///   - title: Its title, in the person's language.
        public init(id: ID, title: String) {
            self.id = id
            self.title = title
        }
    }
}
