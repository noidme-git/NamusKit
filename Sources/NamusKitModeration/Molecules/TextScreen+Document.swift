import Foundation
import NamusKitWire

extension TextScreen {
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
        self = try DocumentReader.screen(from: value)
    }

    /// The screen's document, in the text screen format: canonical JSON (RFC 8785), so one screen is always written
    /// as the same bytes.
    public func document() -> Data {
        var root: [String: JSONValue] = [
            "v": .number(Double(Self.formatVersion)),
            "detectors": .array(detectors.map { DocumentWriter.value(of: $0) }),
            "limits": DocumentWriter.value(of: limits)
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

    /// Reads a document's JSON into a screen's detectors, lists and limits, checking each value's kind and refusing
    /// keys the format doesn't have. What the values may be is checked as the screen is made.
    enum DocumentReader {
        static func screen(from value: JSONValue) throws(DocumentError) -> TextScreen {
            let root = DocumentPath.root
            let object = try Self.object(value, at: root)
            let version = try integer(try required("v", in: object, at: root), at: root.appending("v"))
            guard version <= TextScreen.formatVersion else { throw root.appending("v").error(.newerVersion) }
            guard version >= 1 else { throw root.appending("v").error(.outOfRange) }
            try expectOnly(["v", "detectors", "lists", "limits"], in: object, at: root)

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

            var limits = Limits()
            if let value = object["limits"] {
                let path = root.appending("limits")
                let fields = Fields(object: try Self.object(value, at: path), path: path)
                try expectOnly(["maxLength", "maxFindings"], in: fields.object, at: path)
                limits.maximumLength = try fields.number("maxLength", default: limits.maximumLength)
                limits.maximumFindings = try fields.number("maxFindings", default: limits.maximumFindings)
            }
            return try TextScreen(detectors: detectors, lists: lists, limits: limits)
        }

        private static func detector(from value: JSONValue, at path: DocumentPath) throws(DocumentError) -> Detector {
            let fields = Fields(object: try object(value, at: path), path: path)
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

    /// An object's keys, such as a detector's, read at their paths.
    struct Fields {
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

        /// The limits, with both their numbers.
        static func value(of limits: Limits) -> JSONValue {
            .object([
                "maxLength": .number(Double(limits.maximumLength)),
                "maxFindings": .number(Double(limits.maximumFindings))
            ])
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
