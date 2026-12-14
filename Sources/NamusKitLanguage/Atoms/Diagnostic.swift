/// One problem found in a project: what it is, how serious, where, and how to fix it.
///
/// Every diagnostic has a stable code (``Code-swift.enum``, written `N0106` and the like), the file it's in, a JSON
/// Pointer to the value, and a message in plain words that names the fix. Tools and models read the code and the
/// pointer; people read the message. Messages may quote the document, so they're for the author's screen and never
/// for a log: logs carry only the code, the file and the pointer.
public struct Diagnostic: Hashable, Sendable, CustomStringConvertible {
    /// How serious a problem is.
    public enum Severity: String, Hashable, Sendable, Comparable {
        /// The project can't run until it's fixed.
        case error
        /// The project runs, but something is likely wrong.
        case warning

        /// Whether `lhs` is less serious than `rhs`.
        public static func < (lhs: Severity, rhs: Severity) -> Bool { lhs == .warning && rhs == .error }
    }

    /// What kind of problem it is. The raw value is the case's name, and ``number`` its stable code.
    public enum Code: String, Hashable, Sendable, CaseIterable {
        // Reading a file (N01xx)
        /// The file isn't JSON, or isn't strict JSON: see the message.
        case invalidJSON
        /// An object repeats a key, or holds one key in two Unicode forms.
        case duplicateKey
        /// Arrays and objects nest too deeply.
        case tooDeep
        /// The file is larger than the limit.
        case fileTooLarge
        /// A string holds a control character, DEL or a bidi override.
        case forbiddenCharacter
        /// An object holds a key its shape doesn't have.
        case unknownKey
        /// An object lacks a key its shape requires.
        case missingKey
        /// A value is the wrong kind of JSON: a string where an object goes, and the like.
        case wrongKind
        /// A string doesn't follow its grammar, such as an identifier with a space.
        case invalidFormat
        /// A number, a length or a count is outside its bounds.
        case outOfRange
        /// A value is none of the values or forms allowed there.
        case notOneOf
        /// The file is written in a newer format than this kit reads.
        case unsupportedVersion
        /// The file is written in an older format that no migration brings up to date.
        case unknownVersion
        /// The file's `kind` doesn't belong in its folder.
        case kindMismatch
        /// The file's `id` isn't its file name.
        case idMismatch
        /// A string looks like a secret: a token, a key or a credential.
        case looksLikeSecret
        /// A formula doesn't parse.
        case invalidFormula
        /// A formula is longer, larger or deeper than the limits.
        case formulaTooComplex
        /// A type isn't written in the type grammar.
        case invalidType

        // The project (N02xx)
        /// There's no `app.namus.json`.
        case missingManifest
        /// A file sits where no file of the project goes.
        case unexpectedFile
        /// The project has more files or bytes than the limits.
        case projectTooLarge
        /// A file couldn't be read.
        case unreadableFile
        /// There's no `namus.lock.json`.
        case lockMissing
        /// A file isn't listed in the lock.
        case unlockedFile
        /// A file's SHA-256 isn't the one the lock lists.
        case hashMismatch
        /// The lock lists a file that isn't there.
        case lockedFileMissing
        /// The app needs a newer renderer than the one running it.
        case rendererTooOld

        // References (N03xx)
        /// No screen, and no native screen, has this identifier.
        case unknownScreen
        /// No fragment has this identifier.
        case unknownFragment
        /// No data source has this name.
        case unknownSource
        /// No endpoint has this name.
        case unknownEndpoint
        /// No backend has this identifier.
        case unknownBackend
        /// No link has this identifier.
        case unknownLink
        /// The screen has no alert with this identifier.
        case unknownAlert
        /// The screen has no named action list with this identifier.
        case unknownActionList
        /// No theme has this identifier, or it isn't one of the manifest's choices.
        case unknownTheme
        /// The String Catalog has no such key.
        case unknownStringKey
        /// The vocabulary has no such component.
        case unknownComponent
        /// No record or enumeration has this name, or two have.
        case unknownType
        /// No state is declared under this key.
        case unknownState
        /// The vocabulary has no such data provider.
        case unknownProvider
        /// The manifest names a settings file that isn't there.
        case unknownSettings
        /// The navigation has no tab with this identifier.
        case unknownTab
        /// Two nodes in one screen have the same identifier.
        case duplicateNodeID
        /// Two definitions or registrations have the same name, such as a screen and a native screen. A name the
        /// language keeps for itself is ``reservedName``.
        case duplicateName
        /// A registration takes a name the language keeps for itself: one of its own components, such as `ForEach`,
        /// or a capability in the area of its own actions, such as `navigate.share`. The manifest's `capabilities`
        /// keep to the same rule, so one of the language's own actions there, such as `state.set`, is one too.
        case reservedName

        // Types and properties (N04xx)
        /// A value's type isn't the type expected there.
        case typeMismatch
        /// A component has no property with this name.
        case unknownProperty
        /// A required property, parameter or argument is missing.
        case missingProperty
        /// A text property holds a plain string instead of words.
        case textNeedsWords
        /// A binding names state that can't be written, or is of another type.
        case bindingNotWritable
        /// An optional value is used where a value is required, without being proven present.
        case optionalNotProven
        /// A formula reads a name that doesn't exist there.
        case unknownName
        /// A formula calls a function that isn't in the closed list.
        case unknownFunction
        /// A function is called with the wrong number of arguments.
        case wrongArgumentCount
        /// A component has no slot with this name.
        case unknownSlot
        /// A component has no event with this name.
        case unknownEvent
        /// A component that takes no children has some.
        case childrenNotAllowed
        /// A required slot is missing.
        case missingSlot
        /// Arguments don't match the parameters they're for.
        case parameterMismatch
        /// A formula is given where only a literal is allowed.
        case constantRequired
        /// A plain value is given where a binding is required.
        case bindingRequired
        /// A literal is outside the bounds its declaration sets.
        case valueOutOfRange

        // Capabilities and security (N05xx)
        /// A capability is used but not declared in the manifest.
        case capabilityNotDeclared
        /// A capability is declared but this app's vocabulary doesn't register it.
        case capabilityNotRegistered
        /// A capability is declared but never used.
        case capabilityUnused
        /// A capability that needs the person's action is run from an event that isn't one.
        case userActionRequired
        /// A sensitive value flows somewhere that doesn't accept one.
        case sensitiveFlow
        /// A remote setting decides whether a screen, a link, a capability or a state write can be reached, or is
        /// carried into state or an argument where it could decide that later.
        case remoteSettingGatesFeature
        /// State is marked both sensitive and persisted.
        case sensitivePersisted
        /// A remote settings endpoint isn't a GET on a declared backend.
        case invalidSettingsEndpoint

        // Navigation and structure (N06xx)
        /// No navigation, deep link or tab reaches the screen.
        case unreachableScreen
        /// Named action lists run each other in a cycle with no person's action in between.
        case runCycle
        /// Fragments insert each other in a cycle.
        case fragmentCycle
        /// Fragments nest more deeply than the limit.
        case fragmentTooDeep
        /// A screen or the app has more nodes than the limits.
        case tooManyNodes
        /// Actions nest more deeply, or a list is longer, than the limits.
        case actionsTooDeep
        /// A deep link's pattern doesn't cover the screen's parameters.
        case deepLinkParameters
        /// A control has no name for VoiceOver.
        case missingAccessibleName
        /// A screen has no header for VoiceOver to jump to.
        case missingHeader

        // Words (N07xx)
        /// The project has no String Catalog.
        case missingStringCatalog
        /// A key lacks a translation for a declared locale.
        case missingLocalization
        /// Words are given a different number of arguments than their format takes.
        case argumentCountMismatch
        /// The catalog holds a key nothing uses.
        case unusedString

        // Content (N08xx)
        /// Bundled content doesn't fit its declared type.
        case contentMismatch

        /// The stable code, such as `N0106`: the group's two digits and the code's own two.
        ///
        /// Each code's number is written beside it in ``numbers`` and never changes: a new code takes the next free
        /// number of its group, and a code that's retired keeps its number, unused, so a tool that stored `N0409`
        /// always reads the same problem.
        public var number: String {
            guard let value = Self.numbers[self] else { return FileFormat.codePrefix + "0000" }
            return FileFormat.codePrefix + Self.twoDigits(value / 100) + Self.twoDigits(value % 100)
        }

        /// Every code's number: its group times 100 and its place in the group. Append only.
        static let numbers: [Code: Int] = [
            .invalidJSON: 101, .duplicateKey: 102, .tooDeep: 103, .fileTooLarge: 104, .forbiddenCharacter: 105,
            .unknownKey: 106, .missingKey: 107, .wrongKind: 108, .invalidFormat: 109, .outOfRange: 110,
            .notOneOf: 111, .unsupportedVersion: 112, .unknownVersion: 113, .kindMismatch: 114, .idMismatch: 115,
            .looksLikeSecret: 116, .invalidFormula: 117, .formulaTooComplex: 118, .invalidType: 119,
            .missingManifest: 201, .unexpectedFile: 202, .projectTooLarge: 203, .unreadableFile: 204,
            .lockMissing: 205, .unlockedFile: 206, .hashMismatch: 207, .lockedFileMissing: 208, .rendererTooOld: 209,
            .unknownScreen: 301, .unknownFragment: 302, .unknownSource: 303, .unknownEndpoint: 304,
            .unknownBackend: 305, .unknownLink: 306, .unknownAlert: 307, .unknownActionList: 308, .unknownTheme: 309,
            .unknownStringKey: 310, .unknownComponent: 311, .unknownType: 312, .unknownState: 313,
            .unknownProvider: 314, .unknownSettings: 315, .unknownTab: 316, .duplicateNodeID: 317,
            .duplicateName: 318, .reservedName: 319, .typeMismatch: 401, .unknownProperty: 402, .missingProperty: 403,
            .textNeedsWords: 404, .bindingNotWritable: 405, .optionalNotProven: 406, .unknownName: 407,
            .unknownFunction: 408, .wrongArgumentCount: 409, .unknownSlot: 410, .unknownEvent: 411,
            .childrenNotAllowed: 412, .missingSlot: 413, .parameterMismatch: 414, .constantRequired: 415,
            .bindingRequired: 416, .valueOutOfRange: 417, .capabilityNotDeclared: 501, .capabilityNotRegistered: 502,
            .capabilityUnused: 503, .userActionRequired: 504, .sensitiveFlow: 505, .remoteSettingGatesFeature: 506,
            .sensitivePersisted: 507, .invalidSettingsEndpoint: 508, .unreachableScreen: 601, .runCycle: 602,
            .fragmentCycle: 603, .fragmentTooDeep: 604, .tooManyNodes: 605, .actionsTooDeep: 606,
            .deepLinkParameters: 607, .missingAccessibleName: 608, .missingHeader: 609, .missingStringCatalog: 701,
            .missingLocalization: 702, .argumentCountMismatch: 703, .unusedString: 704, .contentMismatch: 801
        ]

        private static func twoDigits(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
    }

    /// What kind of problem it is.
    public let code: Code
    /// How serious it is.
    public let severity: Severity
    /// The file it's in, relative to the project's folder, such as `screens/product.namus.json`.
    public let file: String
    /// Where in the file.
    public let pointer: JSONPointer
    /// What's wrong and how to fix it, in plain words. May quote the document: never log it.
    public let message: String
    /// For a name nothing declares, such as an unknown screen or component, the names that are declared there,
    /// nearest to the one written first, at most eight; empty for any other problem. A tool offers the first as the
    /// fix, and a model reads the list instead of guessing.
    public let candidates: [String]
    /// For a formula that breaks the grammar, where in the formula's text the problem is, in Unicode scalars from its
    /// start (0 for the first): the token the parser stopped at, or the formula's length when it ended too soon. Nil
    /// for any other problem, and for a formula that's wrong as a whole, as when it's too long. The ``pointer`` names
    /// the formula; the message says the same place in characters, for a person.
    public let formulaOffset: Int?

    /// The most names ``candidates`` holds.
    static let maximumCandidates = 8

    /// A diagnostic.
    ///
    /// - Parameters:
    ///   - candidates: For a name nothing declares, the names declared there, nearest first.
    ///   - formulaOffset: For a formula that breaks the grammar, the place in it, in Unicode scalars from 0.
    public init(
        _ code: Code,
        _ severity: Severity = .error,
        file: String,
        at pointer: JSONPointer,
        _ message: String,
        candidates: [String] = [],
        formulaOffset: Int? = nil
    ) {
        self.code = code
        self.severity = severity
        self.file = file
        self.pointer = pointer
        self.message = message
        self.candidates = candidates
        self.formulaOffset = formulaOffset
    }

    /// The names among `names` someone who wrote `written` most likely meant, nearest first: by the fewest letters
    /// to add, remove or change, ignoring case, then alphabetically; at most ``maximumCandidates``.
    static func candidates(for written: String, among names: some Sequence<String>) -> [String] {
        let target = Array(written.lowercased().unicodeScalars)
        let ranked = Set(names).map { name in (name, editDistance(target, Array(name.lowercased().unicodeScalars))) }
        return ranked.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.prefix(maximumCandidates).map(\.0)
    }

    /// Whether `candidate` is close enough to `written` to suggest as what was meant: at most a third of its letters
    /// apart, and at least one letter allowed.
    static func isNearMiss(_ candidate: String, of written: String) -> Bool {
        let distance = editDistance(
            Array(written.lowercased().unicodeScalars),
            Array(candidate.lowercased().unicodeScalars)
        )
        return distance <= max(1, written.unicodeScalars.count / 3)
    }

    /// The fewest single-letter insertions, removals and changes that turn `lhs` into `rhs`.
    private static func editDistance(_ lhs: [Unicode.Scalar], _ rhs: [Unicode.Scalar]) -> Int {
        guard !lhs.isEmpty else { return rhs.count }
        guard !rhs.isEmpty else { return lhs.count }
        var previous = Array(0...rhs.count)
        var current = Array(repeating: 0, count: rhs.count + 1)
        for (row, left) in lhs.enumerated() {
            current[0] = row + 1
            for (column, right) in rhs.enumerated() {
                let change = previous[column] + (left == right ? 0 : 1)
                current[column + 1] = min(change, previous[column + 1] + 1, current[column] + 1)
            }
            swap(&previous, &current)
        }
        return previous[rhs.count]
    }

    /// The diagnostic as one line for a terminal: `file#/pointer: error N0106 unknownKey: message`.
    public var description: String {
        "\(file)#\(pointer): \(severity.rawValue) \(code.number) \(code.rawValue): \(message)"
    }
}

extension Diagnostic: Encodable {
    /// The keys a diagnostic is encoded under.
    private enum CodingKeys: String, CodingKey {
        case code, name, severity, file, pointer, message, candidates, offset
    }

    /// Encodes the diagnostic for a tool or a model to read, as `{"code": "N0106", "name": "unknownKey", "severity":
    /// "error", "file": "...", "pointer": "/body/props", "message": "...", "candidates": [...], "offset": 4}`, with
    /// `candidates` only when there are some and `offset`, the ``formulaOffset`` in Unicode scalars, only when there's
    /// one. The message may quote the document, so the encoding is for the author's tools and never for a log.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(code.number, forKey: .code)
        try container.encode(code.rawValue, forKey: .name)
        try container.encode(severity.rawValue, forKey: .severity)
        try container.encode(file, forKey: .file)
        try container.encode(pointer.description, forKey: .pointer)
        try container.encode(message, forKey: .message)
        if !candidates.isEmpty { try container.encode(candidates, forKey: .candidates) }
        try container.encodeIfPresent(formulaOffset, forKey: .offset)
    }
}
