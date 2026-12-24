import Foundation
import NamusKitWire

extension ReportCatalogue {
    /// Reads a catalogue from its document, with its words in the person's language, and checks it with
    /// ``validated(requiring:limits:)``.
    ///
    /// The document is the catalogue's one written format, which the operator publishes and its own intake checks
    /// reports against. It's untrusted input, read strictly: one JSON document, with no key repeated in an object,
    /// whose every field the format knows holds a value of its kind; fields it doesn't know are ignored, at every
    /// level. A document in a newer format is refused, so a device that can't read it keeps its last good copy.
    ///
    /// ```json
    /// {"v": 1, "version": 3, "issuedDate": 1800000000, "languages": ["en", "hi"],
    ///  "reasons": [{"id": "scam", "title": {"en": "Scam", "hi": "…"}, "subjects": ["item", "message"],
    ///               "clockID": "standard", "asks": ["links"]}],
    ///  "clocks": [{"id": "standard", "acknowledgeWithin": 86400, "resolveWithin": 1296000}],
    ///  "contact": {"title": {"en": "Complaints officer"}, "email": "…"}, "appealRoute": "https://…"}
    /// ```
    ///
    /// - `v` is the format, 1; `version` is the catalogue's, as the operator counts them.
    /// - `languages` lists the languages the words are given in, the first of them the one every word has.
    /// - Each title, summary and group is an object of words by language. The language picked is the first of
    ///   `languages` the document offers, matched by its whole tag or else by its first part, ignoring case and
    ///   reading an underscore as a hyphen; when it offers none of them, the document's first. A word the document
    ///   doesn't give in the language picked is given in its first.
    /// - A reason's `id`, `title` and `subjects` are required. The rest may be left out: `summary`, `clockID` and
    ///   `group` then hold nothing, its flags `requiresDetails`, `isAnonymous` and `isPinned` read as false, and
    ///   `asks` and `extras` as empty. A known field is never `null`.
    /// - Dates are in whole seconds since 1970, and a clock's times in whole seconds: whole numbers JSON carries
    ///   exactly, at most 2⁵³ − 1, and no date before 1970. `clocks`, `contact` and `appealRoute` may be left out;
    ///   links are absolute.
    ///
    /// - Parameters:
    ///   - document: The document's bytes.
    ///   - languages: The person's languages, the one they prefer first, such as `Locale.preferredLanguages`.
    ///   - required: The reasons the app insists on; none by default.
    ///   - limits: How much a catalogue may hold; the kit's defaults unless the app sets its own.
    /// - Throws: ``ModerationError/invalidCatalogue`` when the document isn't one in this format, or its catalogue
    ///   breaks a rule or a limit, or lacks a required reason.
    public init(
        document: some DataProtocol,
        languages: [String],
        requiring required: Set<Reason.ID> = [],
        limits: Limits = Limits()
    ) throws(ModerationError) {
        let reader = try CatalogueDocument(document, preferring: languages)
        self = try reader.catalogue().validated(requiring: required, limits: limits)
    }

    /// The catalogue's document, with every word under `language`, as canonical JSON (RFC 8785), so the same
    /// catalogue always gives the same bytes.
    ///
    /// Fields that hold nothing, or what they hold when left out, are left out. Dates are written in whole seconds,
    /// rounded down. The document reads back as this catalogue with ``init(document:languages:requiring:limits:)``.
    ///
    /// - Parameter language: The language its words are in, such as `en`.
    /// - Throws: ``ModerationError/invalidCatalogue`` when `language` is empty, or the version or a clock's time is
    ///   past what a JSON number carries exactly.
    public func document(language: String) throws(ModerationError) -> Data {
        guard language.isEmpty == false else { throw .invalidCatalogue }
        let text = { (words: String) in JSONValue.object([language: .string(words)]) }
        var object: [String: JSONValue] = [
            "v": .number(Double(CatalogueDocument.format)),
            "version": try CatalogueDocument.number(version),
            "issuedDate": .number(Double(issuedDate.wholeSeconds)),
            "languages": [.string(language)],
            "reasons": .array(reasons.map { $0.documentValue(text) })
        ]
        if clocks.isEmpty == false {
            object["clocks"] = .array(try clocks.map { clock throws(ModerationError) in try clock.documentValue() })
        }
        object["contact"] = contact?.documentValue(text)
        object["appealRoute"] = appealRoute.map { .string($0.absoluteString) }
        return JSONValue.canonical(.object(object))
    }
}

/// A catalogue's document, parsed and its language picked, read into a catalogue.
struct CatalogueDocument {
    /// The format this kit reads and writes.
    static let format = 1

    /// The document's fields.
    let fields: CatalogueDocumentFields
    /// The languages the document gives its words in, the first of them the one every word has.
    let offered: [String]
    /// The language picked for the person.
    let language: String

    /// Parses `bytes` and picks the language of the first of `preferred` it offers.
    init(_ bytes: some DataProtocol, preferring preferred: [String]) throws(ModerationError) {
        let value: JSONValue
        do {
            value = try JSONValue(parsing: bytes)
        } catch {
            throw .invalidCatalogue
        }
        let fields = try CatalogueDocumentFields(value)
        guard try fields.required("v", \.wholeNumber) == Self.format else { throw .invalidCatalogue }
        let offered = try fields.required("languages") { $0.elements(\.stringValue) }
        let lowercased = offered.map { $0.lowercased() }
        guard offered.isEmpty == false, offered.allSatisfy({ $0.isEmpty == false }),
              Set(lowercased).count == offered.count
        else { throw .invalidCatalogue }
        self.fields = fields
        self.offered = offered
        language = Self.language(offered: offered, preferred: preferred)
    }

    /// The first of `preferred` that `offered` holds, matched by its whole tag and then by its first part, ignoring
    /// case and reading an underscore as a hyphen; `offered`'s first when it holds none of them.
    static func language(offered: [String], preferred: [String]) -> String {
        let primary = { (tag: String) in tag.prefix { $0 != "-" } }
        for wanted in preferred where wanted.isEmpty == false {
            let tag = wanted.replacing("_", with: "-").lowercased()
            if let exact = offered.first(where: { $0.lowercased() == tag }) {
                return exact
            }
            if let near = offered.first(where: { primary($0.lowercased()) == primary(tag) }) {
                return near
            }
        }
        return offered[0]
    }

    /// The catalogue the document holds, in the language picked, not yet checked against its rules.
    func catalogue() throws(ModerationError) -> ReportCatalogue {
        ReportCatalogue(
            version: try fields.required("version", \.wholeNumber),
            issuedDate: try fields.required("issuedDate", \.date),
            reasons: try fields.required("reasons") { $0.elements(\.fields) }
                .map { reason throws(ModerationError) in try self.reason(reason) },
            clocks: try fields.optional("clocks") { $0.elements(\.fields) }?
                .map { clock throws(ModerationError) in try Self.clock(clock) } ?? [],
            contact: try fields.optional("contact", \.fields).map { contact throws(ModerationError) in
                try self.contact(contact)
            },
            appealRoute: try fields.optional("appealRoute", \.absoluteURL)
        )
    }

    private func reason(_ fields: CatalogueDocumentFields) throws(ModerationError) -> ReportCatalogue.Reason {
        let kind = { (value: JSONValue) in value.stringValue.flatMap(ReportSubject.Kind.init(rawValue:)) }
        let ask = { (value: JSONValue) in value.stringValue.flatMap(ReportCatalogue.Reason.Ask.init(rawValue:)) }
        return ReportCatalogue.Reason(
            id: try fields.required("id") { $0.stringValue.flatMap(ReportCatalogue.Reason.ID.init(rawValue:)) },
            title: try fields.required("title", words),
            summary: try fields.optional("summary", words),
            subjects: Set(try fields.required("subjects") { $0.elements(kind) }),
            clockID: try fields.optional("clockID") { $0.stringValue.flatMap(ResponseClock.ID.init(rawValue:)) },
            requiresDetails: try fields.optional("requiresDetails", \.boolValue) ?? false,
            asks: Set(try fields.optional("asks") { $0.elements(ask) } ?? []),
            isAnonymous: try fields.optional("isAnonymous", \.boolValue) ?? false,
            isPinned: try fields.optional("isPinned", \.boolValue) ?? false,
            group: try fields.optional("group", words),
            extras: try fields.optional("extras") { $0.members(\.stringValue) } ?? [:]
        )
    }

    private static func clock(_ fields: CatalogueDocumentFields) throws(ModerationError) -> ResponseClock {
        ResponseClock(
            id: try fields.required("id") { $0.stringValue.flatMap(ResponseClock.ID.init(rawValue:)) },
            acknowledgeWithin: try fields.optional("acknowledgeWithin", \.seconds),
            resolveWithin: try fields.optional("resolveWithin", \.seconds)
        )
    }

    private func contact(_ fields: CatalogueDocumentFields) throws(ModerationError) -> ReportCatalogue.Contact {
        ReportCatalogue.Contact(
            title: try fields.required("title", words),
            name: try fields.optional("name", \.stringValue),
            email: try fields.optional("email", \.stringValue),
            phone: try fields.optional("phone", \.stringValue),
            address: try fields.optional("address", \.stringValue),
            url: try fields.optional("url", \.absoluteURL)
        )
    }

    /// The words of `value`, an object of words by language, in the language picked, else in the document's first;
    /// nil when it isn't such an object, a language offered holds anything but words, or the first is missing.
    private func words(_ value: JSONValue) -> String? {
        guard case .object(let byLanguage) = value else { return nil }
        var given: [String: String] = [:]
        for tag in offered {
            switch byLanguage[tag] {
            case .string(let text): given[tag] = text
            case nil: continue
            default: return nil
            }
        }
        guard let first = given[offered[0]] else { return nil }
        return given[language] ?? first
    }

    /// `number` as a JSON number, when JSON carries it exactly.
    static func number(_ number: some BinaryInteger) throws(ModerationError) -> JSONValue {
        guard number.magnitude <= JSONValue.largestExactInteger else { throw .invalidCatalogue }
        return .number(Double(number))
    }
}

/// The fields of one object in a catalogue's document: each read as the kind the format gives it, a field it doesn't
/// know ignored.
struct CatalogueDocumentFields {
    private let values: [String: JSONValue]

    /// The fields of `value`, which must be an object.
    init(_ value: JSONValue) throws(ModerationError) {
        guard case .object(let values) = value else { throw .invalidCatalogue }
        self.values = values
    }

    /// The field `key`, read by `read`; nil when it's left out.
    ///
    /// - Throws: ``ModerationError/invalidCatalogue`` when it's there but `read` can't read it, `null` among them.
    func optional<Value>(_ key: String, _ read: (JSONValue) -> Value?) throws(ModerationError) -> Value? {
        guard let value = values[key] else { return nil }
        guard let parsed = read(value) else { throw .invalidCatalogue }
        return parsed
    }

    /// The field `key`, read by `read`.
    ///
    /// - Throws: ``ModerationError/invalidCatalogue`` when it's left out, or `read` can't read it.
    func required<Value>(_ key: String, _ read: (JSONValue) -> Value?) throws(ModerationError) -> Value {
        guard let value = try optional(key, read) else { throw .invalidCatalogue }
        return value
    }
}

extension JSONValue {
    /// The string, or nil for another kind of value.
    fileprivate var stringValue: String? {
        if case .string(let string) = self { string } else { nil }
    }

    /// The boolean, or nil for another kind of value.
    fileprivate var boolValue: Bool? {
        if case .bool(let bool) = self { bool } else { nil }
    }

    /// The whole number, when JSON carries it exactly, within ±(2⁵³ − 1); nil for a fraction or another kind of value.
    fileprivate var wholeNumber: Int? {
        guard case .number(let number) = self, number.rounded(.towardZero) == number,
              number.magnitude <= Double(Self.largestExactInteger)
        else { return nil }
        return Int(number)
    }

    /// The date of a whole number of seconds since 1970, from 0 to 2⁵³ − 1; nil for anything else.
    fileprivate var date: Date? {
        wholeNumber.flatMap { $0 >= 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil }
    }

    /// The duration of a whole number of seconds; nil for anything else.
    fileprivate var seconds: Duration? {
        wholeNumber.map { .seconds($0) }
    }

    /// The absolute link the string names; nil for a relative one, or another kind of value.
    fileprivate var absoluteURL: URL? {
        stringValue.flatMap(URL.init(string:)).flatMap { $0.scheme == nil ? nil : $0 }
    }

    /// The fields of the object, or nil for another kind of value.
    fileprivate var fields: CatalogueDocumentFields? {
        try? CatalogueDocumentFields(self)
    }

    /// Each element of the array read by `read`; nil when it isn't an array, or `read` can't read an element.
    fileprivate func elements<Element>(_ read: (JSONValue) -> Element?) -> [Element]? {
        guard case .array(let elements) = self else { return nil }
        var result: [Element] = []
        for element in elements {
            guard let value = read(element) else { return nil }
            result.append(value)
        }
        return result
    }

    /// Each value of the object read by `read`, by key; nil when it isn't an object, or `read` can't read a value.
    fileprivate func members<Value>(_ read: (JSONValue) -> Value?) -> [String: Value]? {
        guard case .object(let members) = self else { return nil }
        var result: [String: Value] = [:]
        for (key, member) in members {
            guard let value = read(member) else { return nil }
            result[key] = value
        }
        return result
    }
}

extension ReportCatalogue.Reason {
    /// The reason as its document writes it, each of its words made a value by `text`.
    func documentValue(_ text: (String) -> JSONValue) -> JSONValue {
        var object: [String: JSONValue] = [
            "id": .string(id.rawValue),
            "title": text(title),
            "subjects": .array(ReportSubject.Kind.allCases.filter(subjects.contains).map { .string($0.rawValue) })
        ]
        object["summary"] = summary.map(text)
        object["clockID"] = clockID.map { .string($0.rawValue) }
        object["group"] = group.map(text)
        if requiresDetails { object["requiresDetails"] = true }
        if isAnonymous { object["isAnonymous"] = true }
        if isPinned { object["isPinned"] = true }
        if asks.isEmpty == false {
            object["asks"] = .array(Ask.allCases.filter(asks.contains).map { .string($0.rawValue) })
        }
        if extras.isEmpty == false {
            object["extras"] = .object(extras.mapValues(JSONValue.string))
        }
        return .object(object)
    }
}

extension ResponseClock {
    /// The clock as its catalogue's document writes it, its times in whole seconds.
    func documentValue() throws(ModerationError) -> JSONValue {
        var object: [String: JSONValue] = ["id": .string(id.rawValue)]
        if let acknowledgeWithin {
            object["acknowledgeWithin"] = try CatalogueDocument.number(acknowledgeWithin.components.seconds)
        }
        if let resolveWithin {
            object["resolveWithin"] = try CatalogueDocument.number(resolveWithin.components.seconds)
        }
        return .object(object)
    }
}

extension ReportCatalogue.Contact {
    /// The contact as its catalogue's document writes it, its title made a value by `text`.
    func documentValue(_ text: (String) -> JSONValue) -> JSONValue {
        var object: [String: JSONValue] = ["title": text(title)]
        object["name"] = name.map(JSONValue.string)
        object["email"] = email.map(JSONValue.string)
        object["phone"] = phone.map(JSONValue.string)
        object["address"] = address.map(JSONValue.string)
        object["url"] = url.map { .string($0.absoluteString) }
        return .object(object)
    }
}
