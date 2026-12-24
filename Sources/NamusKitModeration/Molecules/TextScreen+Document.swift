import Foundation
import NamusKitCore
import NamusKitWire

extension TextScreen {
    /// Why a text screen's document, or a screen built in code, is refused: the problem, and the JSON Pointer
    /// (RFC 6901) of the value it's at in the document, such as `/detectors/0/minRun`.
    ///
    /// A log writes it as its problem alone: the path can hold a list's name or a key someone wrote.
    public struct DocumentError: Error, Sendable, Hashable, CustomStringConvertible {
        /// Where the problem is, as a JSON Pointer; empty for the whole document.
        public let path: String
        /// What the problem is.
        public let problem: DocumentProblem

        /// An error for `problem` at `path`.
        public init(path: String, problem: DocumentProblem) {
            self.path = path
            self.problem = problem
        }

        /// The path and the problem, for a person reading the document.
        public var description: String {
            "\(path.isEmpty ? "the document" : path): \(problem.rawValue)"
        }
    }

    /// What's wrong at a path of a text screen's document.
    public enum DocumentProblem: String, Sendable, Hashable, CaseIterable {
        /// The bytes aren't one strict JSON document.
        case malformed
        /// `v` names a newer format than this kit reads.
        case newerVersion
        /// A key the format requires is missing.
        case missingKey
        /// A key the format doesn't have there.
        case unexpectedKey
        /// A value of the wrong kind: not a string, a whole number, an array or an object where one is needed.
        case wrongType
        /// A number outside the range its key allows.
        case outOfRange
        /// An ID, a class or a list's name that isn't lowercase letters and digits in words joined by `.` or `-`.
        case invalidName
        /// A string its key can't take, such as a host that isn't one, or an entry with no words.
        case invalidValue
        /// A detector type the format doesn't have.
        case unknownDetectorType
        /// A detector's ID that an earlier detector has.
        case repeatedID
        /// A list a detector names that the document doesn't hold.
        case unknownList
    }

    /// The version of the format this kit reads and writes.
    static let formatVersion = 1

    /// Reads a screen from its document, in the text screen format (see <doc:TextScreenFormat>).
    ///
    /// The document is read strictly, as NamusKitWire's `JSONValue(parsing:)` reads JSON, and every key is checked:
    /// a key the format doesn't have, a value of the wrong kind, or a newer version is refused.
    ///
    /// - Parameter document: The document's bytes, in UTF-8.
    /// - Throws: ``DocumentError`` with the path of the first problem.
    public init(document: some DataProtocol) throws(DocumentError) {
        let value: JSONValue
        do {
            value = try JSONValue(parsing: document)
        } catch {
            throw DocumentError(path: "", problem: .malformed)
        }
        let read = try DocumentReader.screen(from: value)
        try self.init(detectors: read.detectors, lists: read.lists)
    }

    /// The screen's document, in the text screen format: canonical JSON (RFC 8785), so one screen is always written
    /// as the same bytes.
    public func document() -> Data {
        var root: [String: JSONValue] = [
            "v": .number(Double(Self.formatVersion)),
            "detectors": .array(detectors.map { DocumentWriter.value(of: $0) })
        ]
        if !lists.isEmpty {
            root["lists"] = .object(lists.mapValues { entries in .array(entries.map { DocumentWriter.value(of: $0) }) })
        }
        do {
            return try CanonicalJSONEncoder().encode(JSONValue.object(root))
        } catch {
            preconditionFailure("A text screen's document holds only whole numbers, which JSON always carries")
        }
    }
}

// MARK: - Paths

extension TextScreen {
    /// Where a value is in a text screen's document.
    struct DocumentPath {
        static let root = DocumentPath(tokens: [])

        private let tokens: [String]

        func appending(_ key: String) -> DocumentPath {
            DocumentPath(tokens: tokens + [key])
        }

        func appending(_ index: Int) -> DocumentPath {
            DocumentPath(tokens: tokens + [String(index)])
        }

        /// The path as a JSON Pointer, with `~` and `/` in keys written `~0` and `~1`.
        var pointer: String {
            tokens.map { "/" + $0.replacing("~", with: "~0").replacing("/", with: "~1") }.joined()
        }

        func error(_ problem: DocumentProblem) -> DocumentError {
            DocumentError(path: pointer, problem: problem)
        }
    }
}

// MARK: - Reading

extension TextScreen {
    /// The detector types of the format, each with its keys besides `id`, `type` and `class`.
    enum DetectorType: String, CaseIterable {
        case digits, checkedNumber, links, email, words, reservedNames

        var keys: [String] {
            switch self {
            case .digits: ["minRun", "maxGap", "numberWords", "multipliers", "prefixes", "leading"]
            case .checkedNumber: ["length", "checksum", "maxGap"]
            case .links: ["schemes", "tlds", "spelledForms", "hosts", "allowedHosts"]
            case .email: ["spelledForms"]
            case .words, .reservedNames: ["lists"]
            }
        }
    }

    /// Reads a document's JSON into detectors and lists, checking each value's kind and refusing keys the format
    /// doesn't have. What the values may be is checked as the screen is made.
    enum DocumentReader {
        static func screen(from value: JSONValue) throws(DocumentError)
            -> (detectors: [Detector], lists: [String: [Entry]]) {
            let root = DocumentPath.root
            let object = try Self.object(value, at: root)
            let version = try integer(try required("v", in: object, at: root), at: root.appending("v"))
            guard version <= TextScreen.formatVersion else { throw root.appending("v").error(.newerVersion) }
            guard version >= 1 else { throw root.appending("v").error(.outOfRange) }
            try expectOnly(["v", "detectors", "lists"], in: object, at: root)

            let detectorsPath = root.appending("detectors")
            var detectors: [Detector] = []
            let detectorValues = try array(try required("detectors", in: object, at: root), at: detectorsPath)
            for (index, value) in detectorValues.enumerated() {
                detectors.append(try detector(from: value, at: detectorsPath.appending(index)))
            }

            var lists: [String: [Entry]] = [:]
            if let value = object["lists"] {
                let listsPath = root.appending("lists")
                for (name, value) in try Self.object(value, at: listsPath).sorted(by: { $0.key < $1.key }) {
                    let path = listsPath.appending(name)
                    var entries: [Entry] = []
                    for (index, value) in try array(value, at: path).enumerated() {
                        entries.append(try entry(from: value, at: path.appending(index)))
                    }
                    lists[name] = entries
                }
            }
            return (detectors, lists)
        }

        private static func detector(from value: JSONValue, at path: DocumentPath) throws(DocumentError) -> Detector {
            let fields = DetectorFields(object: try object(value, at: path), path: path)
            let id = try fields.string("id")
            let `class` = try fields.string("class")
            guard let type = DetectorType(rawValue: try fields.string("type")) else {
                throw path.appending("type").error(.unknownDetectorType)
            }
            try expectOnly(["id", "type", "class"] + type.keys, in: fields.object, at: path)
            switch type {
            case .digits:
                return .digits(
                    id: id, class: `class`, minRun: try fields.number("minRun", default: 8),
                    maxGap: try fields.number("maxGap", default: 1), numberWords: try fields.names("numberWords"),
                    multipliers: try fields.names("multipliers"), prefixes: try fields.names("prefixes"),
                    leading: try fields.numbers("leading")
                )
            case .checkedNumber:
                let length = try fields.number("length")
                guard let checksum = Checksum(rawValue: try fields.string("checksum")) else {
                    throw path.appending("checksum").error(.invalidValue)
                }
                return .checkedNumber(
                    id: id, class: `class`, length: length, checksum: checksum,
                    maxGap: try fields.number("maxGap", default: 1)
                )
            case .links:
                return .links(
                    id: id, class: `class`, schemes: try fields.names("schemes"), tlds: try fields.names("tlds"),
                    spelledForms: try fields.names("spelledForms"), hosts: try fields.names("hosts"),
                    allowedHosts: try fields.names("allowedHosts")
                )
            case .email:
                return .email(id: id, class: `class`, spelledForms: try fields.names("spelledForms"))
            case .words:
                return .words(id: id, class: `class`, lists: try fields.names("lists", required: true))
            case .reservedNames:
                return .reservedNames(id: id, class: `class`, lists: try fields.names("lists", required: true))
            }
        }

        private static func entry(from value: JSONValue, at path: DocumentPath) throws(DocumentError) -> Entry {
            if case .string(let text) = value {
                return Entry(text)
            }
            let object = try Self.object(value, at: path)
            try expectOnly(["text", "value", "class", "mode"], in: object, at: path)
            let text = try string(try required("text", in: object, at: path), at: path.appending("text"))
            var entry = Entry(text)
            if let value = object["value"] {
                entry.value = try integer(value, at: path.appending("value"))
            }
            if let value = object["class"] {
                entry.class = try string(value, at: path.appending("class"))
            }
            if let value = object["mode"] {
                guard let mode = WordMode(rawValue: try string(value, at: path.appending("mode"))) else {
                    throw path.appending("mode").error(.invalidValue)
                }
                entry.mode = mode
            }
            return entry
        }

        // MARK: Values

        fileprivate static func required(_ key: String, in object: [String: JSONValue], at path: DocumentPath)
            throws(DocumentError) -> JSONValue {
            guard let value = object[key] else { throw path.appending(key).error(.missingKey) }
            return value
        }

        fileprivate static func expectOnly(_ keys: [String], in object: [String: JSONValue], at path: DocumentPath)
            throws(DocumentError) {
            if let unexpected = object.keys.filter({ !keys.contains($0) }).min() {
                throw path.appending(unexpected).error(.unexpectedKey)
            }
        }

        fileprivate static func object(_ value: JSONValue, at path: DocumentPath) throws(DocumentError)
            -> [String: JSONValue] {
            guard case .object(let object) = value else { throw path.error(.wrongType) }
            return object
        }

        fileprivate static func array(_ value: JSONValue, at path: DocumentPath) throws(DocumentError) -> [JSONValue] {
            guard case .array(let array) = value else { throw path.error(.wrongType) }
            return array
        }

        fileprivate static func string(_ value: JSONValue, at path: DocumentPath) throws(DocumentError) -> String {
            guard case .string(let string) = value else { throw path.error(.wrongType) }
            return string
        }

        fileprivate static func strings(_ value: JSONValue, at path: DocumentPath) throws(DocumentError) -> [String] {
            var strings: [String] = []
            for (index, element) in try array(value, at: path).enumerated() {
                strings.append(try string(element, at: path.appending(index)))
            }
            return strings
        }

        fileprivate static func integer(_ value: JSONValue, at path: DocumentPath) throws(DocumentError) -> Int {
            guard case .number(let number) = value, number.rounded() == number else { throw path.error(.wrongType) }
            guard let integer = Int(exactly: number) else { throw path.error(.outOfRange) }
            return integer
        }
    }
    /// A detector's keys, read at their paths.
    struct DetectorFields {
        let object: [String: JSONValue]
        let path: DocumentPath

        func string(_ key: String) throws(DocumentError) -> String {
            try DocumentReader.string(try DocumentReader.required(key, in: object, at: path), at: path.appending(key))
        }

        /// The number at `key`, or `fallback` when it's absent; a missing key is refused when there's none.
        func number(_ key: String, default fallback: Int? = nil) throws(DocumentError) -> Int {
            guard let value = object[key] else {
                guard let fallback else { throw path.appending(key).error(.missingKey) }
                return fallback
            }
            return try DocumentReader.integer(value, at: path.appending(key))
        }

        func numbers(_ key: String) throws(DocumentError) -> [Int] {
            guard let value = object[key] else { return [] }
            var numbers: [Int] = []
            for (index, element) in try DocumentReader.array(value, at: path.appending(key)).enumerated() {
                numbers.append(try DocumentReader.integer(element, at: path.appending(key).appending(index)))
            }
            return numbers
        }

        /// The strings at `key`, none when it's absent; a missing key is refused when it's `required`.
        func names(_ key: String, required: Bool = false) throws(DocumentError) -> [String] {
            guard let value = object[key] else {
                guard !required else { throw path.appending(key).error(.missingKey) }
                return []
            }
            return try DocumentReader.strings(value, at: path.appending(key))
        }
    }
}

// MARK: - Writing

extension TextScreen {
    /// Writes detectors and entries as the document holds them.
    enum DocumentWriter {
        static func value(of detector: Detector) -> JSONValue {
            var object: [String: JSONValue] = ["id": .string(detector.id), "class": .string(detector.class)]
            func setNames(_ key: String, _ names: [String]) {
                if !names.isEmpty {
                    object[key] = .array(names.map(JSONValue.string))
                }
            }
            func setNumber(_ key: String, _ number: Int) {
                object[key] = .number(Double(number))
            }
            switch detector.kind {
            case .digits(let digits):
                object["type"] = .string(DetectorType.digits.rawValue)
                setNumber("minRun", digits.minRun)
                setNumber("maxGap", digits.maxGap)
                setNames("numberWords", digits.numberWords)
                setNames("multipliers", digits.multipliers)
                setNames("prefixes", digits.prefixes)
                if !digits.leading.isEmpty {
                    object["leading"] = .array(digits.leading.map { .number(Double($0)) })
                }
            case let .checkedNumber(length, checksum, maxGap):
                object["type"] = .string(DetectorType.checkedNumber.rawValue)
                setNumber("length", length)
                object["checksum"] = .string(checksum.rawValue)
                setNumber("maxGap", maxGap)
            case .links(let links):
                object["type"] = .string(DetectorType.links.rawValue)
                setNames("schemes", links.schemes)
                setNames("tlds", links.tlds)
                setNames("spelledForms", links.spelledForms)
                setNames("hosts", links.hosts)
                setNames("allowedHosts", links.allowedHosts)
            case .email(let spelledForms):
                object["type"] = .string(DetectorType.email.rawValue)
                setNames("spelledForms", spelledForms)
            case .words(let lists):
                object["type"] = .string(DetectorType.words.rawValue)
                object["lists"] = .array(lists.map(JSONValue.string))
            case .reservedNames(let lists):
                object["type"] = .string(DetectorType.reservedNames.rawValue)
                object["lists"] = .array(lists.map(JSONValue.string))
            }
            return .object(object)
        }

        /// An entry as its text alone when it has nothing else, or as an object.
        static func value(of entry: Entry) -> JSONValue {
            guard entry.value != nil || entry.class != nil || entry.mode != nil else { return .string(entry.text) }
            var object: [String: JSONValue] = ["text": .string(entry.text)]
            object["value"] = entry.value.map { .number(Double($0)) }
            object["class"] = entry.class.map(JSONValue.string)
            object["mode"] = entry.mode.map { .string($0.rawValue) }
            return .object(object)
        }
    }
}

extension TextScreen.DocumentError: LoggableError {
    /// The type and the problem, never the path, which can hold a list's name or a key someone wrote.
    public var logDescription: String {
        "TextScreen.DocumentError.\(problem.rawValue)"
    }
}
