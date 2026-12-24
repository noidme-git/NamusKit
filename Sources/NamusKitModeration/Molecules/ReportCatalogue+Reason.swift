extension ReportCatalogue {
    /// A reason people may report for, with what it asks of them and the clock its reports run on.
    public struct Reason: Sendable, Hashable, Codable, Identifiable {
        /// The reason's identifier, which a report names.
        public var id: ID
        /// Its title, in the person's language, as the operator or the app gives it.
        public var title: String
        /// A line saying what it covers; nil when there's none.
        public var summary: String?
        /// The kinds of subject it may be chosen for.
        public var subjects: Set<ReportSubject.Kind>
        /// The clock its reports run on; nil when the operator promises none.
        public var clockID: ResponseClock.ID?
        /// Whether a report for it must say what happened in the person's own words.
        public var requiresDetails: Bool
        /// What else it asks of the person reporting.
        public var asks: Set<Ask>
        /// Whether its reports are filed without the reporter's identity.
        public var isAnonymous: Bool
        /// Whether it's always in the first list, ahead of the rest.
        public var isPinned: Bool
        /// The title of the group it's listed in; nil puts it in the first list.
        public var group: String?
        /// Values for adapters, such as the category a wire format names it by.
        public var extras: [String: String]

        /// Creates a reason.
        ///
        /// - Parameters:
        ///   - id: Its identifier.
        ///   - title: Its title, in the person's language.
        ///   - summary: A line saying what it covers; nil for none.
        ///   - subjects: The kinds of subject it may be chosen for; every kind by default.
        ///   - clockID: The clock its reports run on; nil for none.
        ///   - requiresDetails: Whether a report must say what happened; false by default.
        ///   - asks: What else it asks of the person; nothing by default.
        ///   - isAnonymous: Whether its reports leave out the reporter's identity; false by default.
        ///   - isPinned: Whether it's always first; false by default.
        ///   - group: The title of the group it's listed in; nil for the first list.
        ///   - extras: Values for adapters; none by default.
        public init(
            id: ID,
            title: String,
            summary: String? = nil,
            subjects: Set<ReportSubject.Kind> = Set(ReportSubject.Kind.allCases),
            clockID: ResponseClock.ID? = nil,
            requiresDetails: Bool = false,
            asks: Set<Ask> = [],
            isAnonymous: Bool = false,
            isPinned: Bool = false,
            group: String? = nil,
            extras: [String: String] = [:]
        ) {
            self.id = id
            self.title = title
            self.summary = summary
            self.subjects = subjects
            self.clockID = clockID
            self.requiresDetails = requiresDetails
            self.asks = asks
            self.isAnonymous = isAnonymous
            self.isPinned = isPinned
            self.group = group
            self.extras = extras
        }

        /// Whether the reason keeps the catalogue's rules and limits, given the clocks the catalogue holds.
        func keepsTheRules(clocks: Set<ResponseClock.ID>, limits: Limits) -> Bool {
            (clockID.map(clocks.contains) ?? true)
                && (isPinned && group != nil) == false
                && (isAnonymous && asks.contains(.contact)) == false
                && ReportCatalogue.admits(title, upTo: limits.maximumTitleLength)
                && ReportCatalogue.admits(group, upTo: limits.maximumTitleLength)
                && ReportCatalogue.admits(summary, upTo: limits.maximumSummaryLength)
        }
    }
}

extension ReportCatalogue.Reason {
    /// Something a reason asks of the person reporting, beyond choosing it.
    public enum Ask: String, Sendable, Hashable, Codable, CaseIterable {
        /// Whether they report for someone else.
        case onBehalf
        /// How the operator may reach them.
        case contact
        /// Links to where the problem is.
        case links
        /// Evidence, such as the messages or photos concerned.
        case evidence
    }
}
