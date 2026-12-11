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
        /// Two definitions or registrations have the same name, such as a screen and a native screen.
        case duplicateName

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

        /// The stable code, such as `N0106`: the group's two digits and the case's place in it.
        public var number: String {
            let groups: [[Code]] = [
                [.invalidJSON, .duplicateKey, .tooDeep, .fileTooLarge, .forbiddenCharacter, .unknownKey, .missingKey,
                 .wrongKind, .invalidFormat, .outOfRange, .notOneOf, .unsupportedVersion, .unknownVersion,
                 .kindMismatch, .idMismatch, .looksLikeSecret, .invalidFormula, .formulaTooComplex, .invalidType],
                [.missingManifest, .unexpectedFile, .projectTooLarge, .unreadableFile, .lockMissing, .unlockedFile,
                 .hashMismatch, .lockedFileMissing, .rendererTooOld],
                [.unknownScreen, .unknownFragment, .unknownSource, .unknownEndpoint, .unknownBackend, .unknownLink,
                 .unknownAlert, .unknownActionList, .unknownTheme, .unknownStringKey, .unknownComponent, .unknownType,
                 .unknownState, .unknownProvider, .unknownSettings, .unknownTab, .duplicateNodeID, .duplicateName],
                [.typeMismatch, .unknownProperty, .missingProperty, .textNeedsWords, .bindingNotWritable,
                 .optionalNotProven, .unknownName, .unknownFunction, .wrongArgumentCount, .unknownSlot, .unknownEvent,
                 .childrenNotAllowed, .missingSlot, .parameterMismatch, .constantRequired, .bindingRequired,
                 .valueOutOfRange],
                [.capabilityNotDeclared, .capabilityNotRegistered, .capabilityUnused, .userActionRequired,
                 .sensitiveFlow, .remoteSettingGatesFeature, .sensitivePersisted, .invalidSettingsEndpoint],
                [.unreachableScreen, .runCycle, .fragmentCycle, .fragmentTooDeep, .tooManyNodes, .actionsTooDeep,
                 .deepLinkParameters, .missingAccessibleName, .missingHeader],
                [.missingStringCatalog, .missingLocalization, .argumentCountMismatch, .unusedString],
                [.contentMismatch]
            ]
            for (group, codes) in groups.enumerated() {
                if let index = codes.firstIndex(of: self) {
                    return FileFormat.codePrefix + Self.twoDigits(group + 1) + Self.twoDigits(index + 1)
                }
            }
            return FileFormat.codePrefix + "0000"
        }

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

    /// A diagnostic.
    public init(_ code: Code, _ severity: Severity = .error, file: String, at pointer: JSONPointer, _ message: String) {
        self.code = code
        self.severity = severity
        self.file = file
        self.pointer = pointer
        self.message = message
    }

    /// The diagnostic as one line for a terminal: `file#/pointer: error N0106 unknownKey: message`.
    public var description: String {
        "\(file)#\(pointer): \(severity.rawValue) \(code.number) \(code.rawValue): \(message)"
    }
}
