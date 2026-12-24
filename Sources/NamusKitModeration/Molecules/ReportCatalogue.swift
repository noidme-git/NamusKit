import Foundation

/// The reasons an operator lets people report for, the clocks it promises to answer them by, and whom to contact,
/// which the app shows and every ``Report`` names a reason of.
///
/// The operator publishes it as its document, the catalogue's one written format, and it's untrusted input even when
/// it's signed: ``init(document:languages:requiring:limits:)`` reads it strictly in the person's language and checks
/// it with ``validated(requiring:limits:)``, and the app falls back to a catalogue of its own when it's refused.
/// ``document(language:)`` writes one.
///
/// ```swift
/// let catalogue = (try? ReportCatalogue(document: published, languages: Locale.preferredLanguages,
///                                       requiring: [childSafety])) ?? fallback
/// let (first, groups) = catalogue.reasons(for: subject.kind)
/// ```
///
/// Every word in it is the operator's or the app's: the kit ships none. Pure value code: it doesn't log.
public struct ReportCatalogue: Sendable, Hashable {
    /// The catalogue's version, as the operator counts them.
    public var version: Int
    /// When the operator issued it.
    public var issuedDate: Date
    /// The reasons people may choose from, in the operator's order.
    public var reasons: [Reason]
    /// The clocks the reasons run on.
    public var clocks: [ResponseClock]
    /// Whom people may contact about their reports; nil when the operator names no one.
    public var contact: Contact?
    /// Where people may appeal a decision beyond the operator; nil when it names nowhere.
    public var appealRoute: URL?

    /// Creates a catalogue.
    ///
    /// - Parameters:
    ///   - version: Its version, as the operator counts them.
    ///   - issuedDate: When the operator issued it.
    ///   - reasons: The reasons people may choose from, in the operator's order.
    ///   - clocks: The clocks the reasons run on; none by default.
    ///   - contact: Whom people may contact about their reports; nil for no one.
    ///   - appealRoute: Where people may appeal beyond the operator; nil for nowhere.
    public init(
        version: Int,
        issuedDate: Date,
        reasons: [Reason],
        clocks: [ResponseClock] = [],
        contact: Contact? = nil,
        appealRoute: URL? = nil
    ) {
        self.version = version
        self.issuedDate = issuedDate
        self.reasons = reasons
        self.clocks = clocks
        self.contact = contact
        self.appealRoute = appealRoute
    }

    /// The catalogue, once it's known to keep its rules and `limits` and to hold every reason in `required`.
    ///
    /// Its rules: reasons' and clocks' identifiers are each unique, every clock a reason names is in the catalogue,
    /// every clock promises only times after a report is filed, no pinned reason sits in a group, no anonymous reason
    /// asks for contact details, and every word the app shows holds something to see.
    ///
    /// - Parameters:
    ///   - required: The reasons the app insists on, such as one it must always offer; none by default.
    ///   - limits: How much a catalogue may hold; the kit's defaults unless the app sets its own.
    /// - Throws: ``ModerationError/invalidCatalogue`` when it breaks a rule or a limit, or lacks a required reason.
    public func validated(
        requiring required: Set<Reason.ID> = [],
        limits: Limits = Limits()
    ) throws(ModerationError) -> ReportCatalogue {
        guard reasons.count <= limits.maximumReasons, clocks.count <= limits.maximumClocks else {
            throw .invalidCatalogue
        }
        let reasonIDs = Set(reasons.map(\.id))
        let clockIDs = Set(clocks.map(\.id))
        guard reasonIDs.count == reasons.count,
              clockIDs.count == clocks.count,
              required.isSubset(of: reasonIDs),
              clocks.allSatisfy(\.keepsTheRules),
              contact?.keepsTheRules(limits: limits) ?? true,
              reasons.allSatisfy({ $0.keepsTheRules(clocks: clockIDs, limits: limits) })
        else { throw .invalidCatalogue }
        return self
    }

    /// Whether the app may show `text`: there's none, or it holds something to see in at most `length` characters,
    /// counted as a person sees them.
    static func admits(_ text: String?, upTo length: Int) -> Bool {
        guard let text else { return true }
        return text.count <= length && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    /// The reasons for reporting a kind of subject, as the app lists them.
    ///
    /// The first list holds the pinned reasons, then the reasons in no group, each in the catalogue's order. The
    /// groups follow in the order the catalogue first names each, their reasons in its order; a group with no reason
    /// for `kind` is left out.
    ///
    /// - Parameter kind: The kind of subject reported.
    public func reasons(for kind: ReportSubject.Kind) -> (first: [Reason], groups: [Group]) {
        let listed = reasons.filter { $0.subjects.contains(kind) }
        let pinned = listed.filter(\.isPinned)
        let unpinned = listed.filter { $0.isPinned == false }
        var seen: Set<String> = []
        let titles = unpinned.compactMap(\.group).filter { seen.insert($0).inserted }
        let grouped = Dictionary(grouping: unpinned.filter { $0.group != nil }) { $0.group ?? "" }
        return (
            first: pinned + unpinned.filter { $0.group == nil },
            groups: titles.map { Group(title: $0, reasons: grouped[$0] ?? []) }
        )
    }

    /// The clock reports for `reason` run on; nil when the reason names none or isn't in the catalogue.
    ///
    /// - Parameter reason: The reason's identifier.
    public func clock(for reason: Reason.ID) -> ResponseClock? {
        guard let clockID = reasons.first(where: { $0.id == reason })?.clockID else { return nil }
        return clocks.first { $0.id == clockID }
    }
}

extension ReportCatalogue {
    /// A group of reasons the app lists after the first list, under the group's title.
    public struct Group: Sendable, Hashable {
        /// The group's title, in the person's language, as the operator gives it.
        public let title: String
        /// The group's reasons, in the catalogue's order.
        public let reasons: [Reason]
    }

    /// How much a catalogue may hold, so a published one stays within what the app shows.
    public struct Limits: Sendable, Hashable {
        /// The most reasons. 64 by default.
        public var maximumReasons: Int
        /// The most clocks. 16 by default.
        public var maximumClocks: Int
        /// The most characters a reason's, a group's or the contact's title may hold, counted as a person sees them.
        /// 120 by default.
        public var maximumTitleLength: Int
        /// The most characters a reason's summary may hold, counted as a person sees them. 400 by default.
        public var maximumSummaryLength: Int
        /// The most characters the contact's name, email address, phone number and postal address may each hold,
        /// counted as a person sees them. 254 by default, an email address's longest.
        public var maximumContactLength: Int

        /// Creates limits.
        ///
        /// - Parameters:
        ///   - maximumReasons: The most reasons; 64 by default.
        ///   - maximumClocks: The most clocks; 16 by default.
        ///   - maximumTitleLength: The most characters of a title; 120 by default.
        ///   - maximumSummaryLength: The most characters of a summary; 400 by default.
        ///   - maximumContactLength: The most characters of the contact's name, email, phone or address; 254 by
        ///     default.
        public init(
            maximumReasons: Int = 64,
            maximumClocks: Int = 16,
            maximumTitleLength: Int = 120,
            maximumSummaryLength: Int = 400,
            maximumContactLength: Int = 254
        ) {
            self.maximumReasons = maximumReasons
            self.maximumClocks = maximumClocks
            self.maximumTitleLength = maximumTitleLength
            self.maximumSummaryLength = maximumSummaryLength
            self.maximumContactLength = maximumContactLength
        }
    }

    /// Whom people may contact about their reports, such as the operator's grievance officer, in the operator's words.
    public struct Contact: Sendable, Hashable {
        /// The contact's title, such as their role.
        public var title: String
        /// Their name; nil when the operator gives none.
        public var name: String?
        /// Their email address; nil for none.
        public var email: String?
        /// Their phone number; nil for none.
        public var phone: String?
        /// Their postal address; nil for none.
        public var address: String?
        /// A page to reach them through; nil for none.
        public var url: URL?

        /// Creates a contact.
        ///
        /// - Parameters:
        ///   - title: Their title, such as their role.
        ///   - name: Their name; nil for none.
        ///   - email: Their email address; nil for none.
        ///   - phone: Their phone number; nil for none.
        ///   - address: Their postal address; nil for none.
        ///   - url: A page to reach them through; nil for none.
        public init(
            title: String,
            name: String? = nil,
            email: String? = nil,
            phone: String? = nil,
            address: String? = nil,
            url: URL? = nil
        ) {
            self.title = title
            self.name = name
            self.email = email
            self.phone = phone
            self.address = address
            self.url = url
        }

        /// Whether the contact keeps the catalogue's rules and limits: its title, and the name, email address, phone
        /// number and postal address it gives, each hold something to see within its length.
        func keepsTheRules(limits: Limits) -> Bool {
            let fields = [name, email, phone, address]
            return ReportCatalogue.admits(title, upTo: limits.maximumTitleLength)
                && fields.allSatisfy { ReportCatalogue.admits($0, upTo: limits.maximumContactLength) }
        }
    }
}
