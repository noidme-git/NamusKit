import Foundation
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// The operator's catalogue of reasons: checked as the untrusted input it is, listed for a kind of subject, and its
/// clocks found.
struct ReportCatalogueTests {
    // MARK: Checking

    @Test("A catalogue within its rules and limits comes back as it is")
    func valid() throws {
        let catalogue = try Self.catalogue()
        #expect(try catalogue.validated() == catalogue)
    }

    @Test("A catalogue breaking a rule is refused as invalid", arguments: BrokenRule.allCases)
    func brokenRule(_ rule: BrokenRule) throws {
        let catalogue = try rule.catalogue()
        #expect(throws: ModerationError.invalidCatalogue) { try catalogue.validated() }
    }

    @Test("A catalogue with a word the app would show as nothing is refused as invalid", arguments: BlankWord.allCases)
    func blankWord(_ word: BlankWord) throws {
        let catalogue = try word.catalogue()
        #expect(throws: ModerationError.invalidCatalogue) { try catalogue.validated() }
    }

    @Test("A catalogue past a limit is refused as invalid", arguments: PassedLimit.allCases)
    func passedLimit(_ limit: PassedLimit) throws {
        let catalogue = try limit.catalogue()
        #expect(throws: ModerationError.invalidCatalogue) { try catalogue.validated() }
    }

    @Test("A catalogue at every limit is valid: 64 reasons, 16 clocks, titles of 120 and summaries of 400 characters")
    func atTheLimits() throws {
        // A joined emoji is one character of 7 code points and 25 bytes, a flag one of 2 and 8: lengths are counted
        // as a person sees them.
        let clocks = try (1...16).map { ResponseClock(id: try Self.clockID("clock-\($0)")) }
        var reasons = try (2...64).map { try Self.reason("reason-\($0)") }
        reasons.append(try Self.reason(
            "reason-1",
            title: String(repeating: SampleText.joinedEmoji, count: 120),
            summary: String(repeating: SampleText.flag, count: 400),
            group: String(repeating: SampleText.joinedEmoji, count: 120)
        ))
        let line = String(repeating: SampleText.joinedEmoji, count: 254)
        let catalogue = try Self.catalogue(
            reasons: reasons,
            clocks: clocks,
            contact: ReportCatalogue.Contact(
                title: String(repeating: SampleText.joinedEmoji, count: 120),
                name: line,
                email: line,
                phone: line,
                address: line
            )
        )
        #expect(try catalogue.validated() == catalogue)
    }

    @Test("Limits the app sets are the ones checked, tighter or looser than the kit's")
    func appLimits() throws {
        let two = try Self.catalogue()
        #expect(throws: ModerationError.invalidCatalogue) {
            try two.validated(limits: ReportCatalogue.Limits(maximumReasons: 1))
        }
        let many = try Self.catalogue(reasons: (1...65).map { try Self.reason("reason-\($0)") }, clocks: [])
        #expect(throws: ModerationError.invalidCatalogue) { try many.validated() }
        #expect(try many.validated(limits: ReportCatalogue.Limits(maximumReasons: 65)) == many)
        let phone = ReportCatalogue.Contact(title: "Grievance officer", phone: "+91 12345")
        let reachable = try Self.catalogue(contact: phone)
        #expect(throws: ModerationError.invalidCatalogue) {
            try reachable.validated(limits: ReportCatalogue.Limits(maximumContactLength: 8))
        }
        #expect(try reachable.validated(limits: ReportCatalogue.Limits(maximumContactLength: 9)) == reachable)
    }

    @Test("A catalogue lacking a reason the app requires is refused, and one holding it passes")
    func requiredReason() throws {
        let catalogue = try Self.catalogue()
        #expect(throws: ModerationError.invalidCatalogue) {
            try catalogue.validated(requiring: [try Self.reasonID("child-safety")])
        }
        #expect(try catalogue.validated(requiring: [try Self.reasonID("urgent")]) == catalogue)
    }

    // MARK: Listing

    @Test("The first list holds the pinned reasons, then the ungrouped ones, each in the catalogue's order")
    func pinnedFirst() throws {
        let catalogue = try Self.catalogue(reasons: [
            try Self.reason("spam"),
            try Self.reason("scam", group: "Money"),
            try Self.reason("urgent", isPinned: true),
            try Self.reason("other")
        ])
        let first = catalogue.reasons(for: .item).first.map(\.id.rawValue)
        #expect(first == ["urgent", "spam", "other"])
    }

    @Test("Grouped reasons come in groups, in the order the catalogue first names each group")
    func grouping() throws {
        let catalogue = try Self.catalogue(reasons: [
            try Self.reason("fake-price", group: "Money"),
            try Self.reason("rude", group: "Behaviour"),
            try Self.reason("spam"),
            try Self.reason("scam", group: "Money")
        ])
        let groups = catalogue.reasons(for: .item).groups
        #expect(groups.map(\.title) == ["Money", "Behaviour"])
        #expect(groups.map { $0.reasons.map(\.id.rawValue) } == [["fake-price", "scam"], ["rude"]])
    }

    @Test("Only the reasons for the kind of subject reported are listed, and a group with none is left out")
    func forTheKind() throws {
        let catalogue = try Self.catalogue(reasons: [
            try Self.reason("spam", subjects: [.item, .message]),
            try Self.reason("fake-profile", subjects: [.person], group: "People"),
            try Self.reason("urgent", isPinned: true)
        ])
        let listed = catalogue.reasons(for: .message)
        #expect(listed.first.map(\.id.rawValue) == ["urgent", "spam"])
        #expect(listed.groups.isEmpty)
    }

    // MARK: Clocks

    @Test("A reason's clock is found by the reason; a reason with none, or unknown, has none")
    func clockForReason() throws {
        let catalogue = try Self.catalogue()
        let fast = try Self.clockID("fast")
        #expect(catalogue.clock(for: try Self.reasonID("urgent"))?.id == fast)
        #expect(catalogue.clock(for: try Self.reasonID("spam")) == nil)
        #expect(catalogue.clock(for: try Self.reasonID("missing")) == nil)
    }

    // MARK: Coding

    @Test("A clock is coded with its times in whole seconds")
    func coding() throws {
        let clock = ResponseClock(id: try Self.clockID("fast"), acknowledgeWithin: .seconds(7_200))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let text = try #require(String(bytes: try encoder.encode(clock), encoding: .utf8))
        #expect(text == #"{"acknowledgeWithin":7200,"id":"fast"}"#)
    }

    @Test(
        "The catalogue's document is its one written format: the catalogue, a reason and a contact code no other way",
        arguments: Written.allCases
    )
    func oneWrittenFormat(_ written: Written) {
        #expect((written.type is any Decodable.Type) == false)
        #expect((written.type is any Encodable.Type) == false)
    }

    // MARK: Samples

    /// A rule a catalogue can break.
    enum BrokenRule: CaseIterable {
        case duplicateReason, duplicateClock, missingClock, pinnedInGroup, anonymousAsksForContact
        case negativeAcknowledgement, instantResolution

        func catalogue() throws -> ReportCatalogue {
            var catalogue = try ReportCatalogueTests.catalogue()
            switch self {
            case .duplicateReason:
                catalogue.reasons.append(try ReportCatalogueTests.reason("spam"))
            case .duplicateClock:
                catalogue.clocks.append(ResponseClock(id: try ReportCatalogueTests.clockID("fast")))
            case .missingClock:
                catalogue.reasons[0].clockID = try ReportCatalogueTests.clockID("slow")
            case .pinnedInGroup:
                catalogue.reasons[0].isPinned = true
                catalogue.reasons[0].group = "Money"
            case .anonymousAsksForContact:
                catalogue.reasons[0].isAnonymous = true
                catalogue.reasons[0].asks = [.links, .contact]
            case .negativeAcknowledgement:
                catalogue.clocks[0].acknowledgeWithin = .seconds(-3_600)
            case .instantResolution:
                catalogue.clocks[0].resolveWithin = .zero
            }
            return catalogue
        }
    }

    /// A word the app shows that a catalogue can leave with nothing to see: empty, or only spaces and line breaks.
    enum BlankWord: CaseIterable {
        case reasonTitle, groupTitle, summary, contactTitle, contactName

        func catalogue() throws -> ReportCatalogue {
            var catalogue = try ReportCatalogueTests.catalogue()
            switch self {
            case .reasonTitle:
                catalogue.reasons[0].title = SampleText.empty
            case .groupTitle:
                catalogue.reasons[0].group = SampleText.whitespace
            case .summary:
                catalogue.reasons[0].summary = SampleText.empty
            case .contactTitle:
                catalogue.contact = ReportCatalogue.Contact(title: SampleText.whitespace)
            case .contactName:
                catalogue.contact = ReportCatalogue.Contact(title: "Grievance officer", name: SampleText.whitespace)
            }
            return catalogue
        }
    }

    /// A limit a catalogue can pass, each by one.
    enum PassedLimit: CaseIterable {
        case reasons, clocks, title, groupTitle, contactTitle, summary
        case contactName, contactEmail, contactPhone, contactAddress

        func catalogue() throws -> ReportCatalogue {
            var catalogue = try ReportCatalogueTests.catalogue()
            switch self {
            case .reasons:
                catalogue.reasons = try (1...65).map { try ReportCatalogueTests.reason("reason-\($0)") }
            case .clocks:
                catalogue.clocks = try (1...17).map { ResponseClock(id: try ReportCatalogueTests.clockID("c\($0)")) }
                catalogue.reasons[1].clockID = catalogue.clocks[0].id
            case .title:
                catalogue.reasons[0].title = String(repeating: "t", count: 121)
            case .groupTitle:
                catalogue.reasons[0].group = String(repeating: "g", count: 121)
            case .contactTitle:
                catalogue.contact = ReportCatalogue.Contact(title: String(repeating: "c", count: 121))
            case .summary:
                catalogue.reasons[0].summary = String(repeating: "s", count: 401)
            case .contactName:
                catalogue.contact = ReportCatalogue.Contact(title: "Grievance officer", name: Self.pastTheLine)
            case .contactEmail:
                catalogue.contact = ReportCatalogue.Contact(title: "Grievance officer", email: Self.pastTheLine)
            case .contactPhone:
                catalogue.contact = ReportCatalogue.Contact(title: "Grievance officer", phone: Self.pastTheLine)
            case .contactAddress:
                catalogue.contact = ReportCatalogue.Contact(title: "Grievance officer", address: Self.pastTheLine)
            }
            return catalogue
        }

        /// One character more than a contact's name, email address, phone number or postal address may hold.
        static let pastTheLine = String(repeating: "a", count: 255)
    }

    /// A valid catalogue: "spam" with no clock, and the pinned "urgent" on the "fast" clock.
    static func catalogue(
        reasons: [ReportCatalogue.Reason]? = nil,
        clocks: [ResponseClock]? = nil,
        contact: ReportCatalogue.Contact? = nil
    ) throws -> ReportCatalogue {
        ReportCatalogue(
            version: 1,
            issuedDate: Date(timeIntervalSinceReferenceDate: 0),
            reasons: try reasons ?? [
                reason("spam"),
                reason("urgent", clockID: clockID("fast"), isPinned: true)
            ],
            clocks: try clocks ?? [ResponseClock(id: clockID("fast"), acknowledgeWithin: .seconds(7_200))],
            contact: contact
        )
    }

    static func reason(
        _ id: String,
        title: String = "A reason",
        summary: String? = nil,
        subjects: Set<ReportSubject.Kind> = Set(ReportSubject.Kind.allCases),
        clockID: ResponseClock.ID? = nil,
        isPinned: Bool = false,
        group: String? = nil
    ) throws -> ReportCatalogue.Reason {
        ReportCatalogue.Reason(
            id: try reasonID(id),
            title: title,
            summary: summary,
            subjects: subjects,
            clockID: clockID,
            isPinned: isPinned,
            group: group
        )
    }

    static func reasonID(_ text: String) throws -> ReportCatalogue.Reason.ID {
        try #require(ReportCatalogue.Reason.ID(rawValue: text))
    }

    static func clockID(_ text: String) throws -> ResponseClock.ID {
        try #require(ResponseClock.ID(rawValue: text))
    }
}

extension ReportCatalogueTests {
    /// The catalogue's types its document writes.
    enum Written: CaseIterable, Sendable {
        case catalogue, reason, contact

        var type: Any.Type {
            switch self {
            case .catalogue: ReportCatalogue.self
            case .reason: ReportCatalogue.Reason.self
            case .contact: ReportCatalogue.Contact.self
            }
        }
    }
}
