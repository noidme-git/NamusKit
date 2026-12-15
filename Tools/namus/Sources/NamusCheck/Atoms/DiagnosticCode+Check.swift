import NamusKitLanguage
import NamusSyntax

// The codes the check reports beyond those of reading a file, which NamusSyntax defines, each defined once here
// (spec 7.7, 7.8). A code of the 0.1 format (groups N01 to N08)
// keeps the number and the name 0.1 §14 gives it, read from the 0.1 format's own kit, so the two can never differ.

extension DiagnosticCode {
    /// The code 0.1 §14 gives `code`: its number and its name.
    init(_ code: NamusKitLanguage.Diagnostic.Code) {
        self.init(Int(code.number.dropFirst()) ?? 0, code.rawValue)
    }
}

// MARK: - The 0.1 format (0.1 §14)

extension DiagnosticCode {
    /// N0105: a string the IR's clean-text rule refuses, such as one that holds a bidi mark.
    static let forbiddenCharacterInIR = Self(.forbiddenCharacter)
    /// N0109: a value that doesn't have its form, or a list that holds one value twice.
    static let invalidFormat = Self(.invalidFormat)
    /// N0110: a value, a count or a length outside its bounds.
    static let outOfRange = Self(.outOfRange)
    /// N0111: a value that is none of those allowed there.
    static let notOneOf = Self(.notOneOf)
    /// N0116: a string that looks like a credential.
    static let looksLikeSecret = Self(.looksLikeSecret)
    /// N0118: a formula longer, larger or deeper than its limits.
    static let formulaTooComplex = Self(.formulaTooComplex)
    /// N0119: a built-in type with the wrong number of type arguments.
    static let invalidType = Self(.invalidType)
    /// N0201: the project has no manifest.
    static let missingManifest = Self(.missingManifest)
    /// N0202: a file a project never holds.
    static let unexpectedFile = Self(.unexpectedFile)
    /// N0301: a screen nothing declares.
    static let unknownScreen = Self(.unknownScreen)
    /// N0303: a source the screen doesn't have.
    static let unknownSource = Self(.unknownSource)
    /// N0304: an endpoint, or a library file, nothing declares.
    static let unknownEndpoint = Self(.unknownEndpoint)
    /// N0305: a backend the manifest doesn't have.
    static let unknownBackend = Self(.unknownBackend)
    /// N0306: a link the manifest doesn't have.
    static let unknownLink = Self(.unknownLink)
    /// N0307: an alert the screen doesn't have.
    static let unknownAlert = Self(.unknownAlert)
    /// N0308: an action the declaration doesn't have.
    static let unknownActionList = Self(.unknownActionList)
    /// N0309: a theme with no theme file.
    static let unknownTheme = Self(.unknownTheme)
    /// N0311: a component nothing declares.
    static let unknownComponent = Self(.unknownComponent)
    /// N0312: a type nothing declares.
    static let unknownType = Self(.unknownType)
    /// N0313: a state the manifest doesn't have.
    static let unknownState = Self(.unknownState)
    /// N0314: a data provider the vocabulary doesn't have.
    static let unknownProvider = Self(.unknownProvider)
    /// N0315: a settings file the project doesn't have.
    static let unknownSettings = Self(.unknownSettings)
    /// N0316: a tab the manifest doesn't have.
    static let unknownTab = Self(.unknownTab)
    /// N0318: one name declared twice.
    static let duplicateName = Self(.duplicateName)
    /// N0319: a name the language keeps.
    static let reservedName = Self(.reservedName)
    /// N0401: a value not accepted where it stands.
    static let typeMismatch = Self(.typeMismatch)
    /// N0402: a property or a label the callee doesn't have.
    static let unknownProperty = Self(.unknownProperty)
    /// N0403: a required property or parameter that is missing.
    static let missingProperty = Self(.missingProperty)
    /// N0404: a text place that holds a value that gives only constant strings.
    static let textNeedsWords = Self(.textNeedsWords)
    /// N0405: a binding that names no state.
    static let bindingNotWritable = Self(.bindingNotWritable)
    /// N0406: an optional value used where it isn't proven present.
    static let optionalNotProven = Self(.optionalNotProven)
    /// N0407: a name nothing declares.
    static let unknownName = Self(.unknownName)
    /// N0408: a function the language doesn't have.
    static let unknownFunction = Self(.unknownFunction)
    /// N0409: too many or too few arguments.
    static let wrongArgumentCount = Self(.wrongArgumentCount)
    /// N0410: a slot the atom doesn't have.
    static let unknownSlot = Self(.unknownSlot)
    /// N0411: an event the atom or the screen doesn't report.
    static let unknownEvent = Self(.unknownEvent)
    /// N0412: view statements in the block of an atom that takes neither children nor content.
    static let childrenNotAllowed = Self(.childrenNotAllowed)
    /// N0414: a label the callee doesn't have.
    static let parameterMismatch = Self(.parameterMismatch)
    /// N0415: a value that isn't a constant where a constant goes.
    static let constantRequired = Self(.constantRequired)
    /// N0416: a value where a parameter takes a binding.
    static let bindingRequired = Self(.bindingRequired)
    /// N0417: a value outside a state's bounds.
    static let valueOutOfRange = Self(.valueOutOfRange)
    /// N0501: a capability the manifest doesn't need.
    static let capabilityNotDeclared = Self(.capabilityNotDeclared)
    /// N0502: a capability the vocabulary doesn't register.
    static let capabilityNotRegistered = Self(.capabilityNotRegistered)
    /// N0503: a capability the manifest needs, which nothing uses.
    static let capabilityUnused = Self(.capabilityUnused)
    /// N0504: a capability that needs the person's action, run from an event that isn't one.
    static let userActionRequired = Self(.userActionRequired)
    /// N0505: a sensitive value that flows where it may not.
    static let sensitiveFlow = Self(.sensitiveFlow)
    /// N0507: state both sensitive and kept between runs.
    static let sensitivePersisted = Self(.sensitivePersisted)
    /// N0601: a screen nothing reaches, whose severity the build decides (7.3).
    static let unreachableScreen = Self(.unreachableScreen)
    /// N0602: actions that run one another in a cycle.
    static let runCycle = Self(.runCycle)
    /// N0606: actions nested too deeply, or a list of actions too long.
    static let actionsTooDeep = Self(.actionsTooDeep)
    /// N0607: a deep link's pattern that doesn't cover its screen's parameters.
    static let deepLinkParameters = Self(.deepLinkParameters)
    /// N0608: a control with no name for VoiceOver.
    static let missingAccessibleName = Self(.missingAccessibleName)
    /// N0702: a key with no translation for a locale the manifest lists.
    static let missingLocalization = Self(.missingLocalization)
    /// N0703: a translation that leaves out a position of its text.
    static let argumentCountMismatch = Self(.argumentCountMismatch)
}

// MARK: - Structure checks (spec 5.12)

extension DiagnosticCode {
    /// N1045: the file's declarations don't fit its kind.
    static let fileKind = Self(1045, "fileKind")
    /// N1046: the file's name doesn't fit its declaration, isn't a valid name, or differs from another file's name
    /// only in case.
    static let fileName = Self(1046, "fileName")
    /// N1047: two imports with the same path or the same name.
    static let duplicateImport = Self(1047, "duplicateImport")
    /// N1048: a member the declaration doesn't take, more of one than it takes, or `public` where it can't stand.
    static let notAllowedHere = Self(1048, "notAllowedHere")
    /// N1053: a slot placement whose name is an action of its declaration; an action runs from an event (5.6).
    static let actionInView = Self(1053, "actionInView")
}

// MARK: - Static rules (spec 8.13)

extension DiagnosticCode {
    /// N0901: a type at a boundary with no mark.
    static let markRequired = Self(901, "markRequired")
    /// N0902: a mark where the place takes the sensitivity of what it reads.
    static let markNotTaken = Self(902, "markNotTaken")
    /// N1101: a manifest with no `edition`.
    static let missingEdition = Self(1101, "missingEdition")
    /// N1102: an edition this compiler doesn't implement.
    static let unsupportedEdition = Self(1102, "unsupportedEdition")
    /// N1103: a name that hides another one visible where it is declared.
    static let shadowedName = Self(1103, "shadowedName")
    /// N1104: a property, a modifier or a label given twice.
    static let givenTwice = Self(1104, "givenTwice")
    /// N1105: an argument out of the order of the parameters.
    static let argumentOrder = Self(1105, "argumentOrder")
    /// N1106: two texts that derive one key.
    static let stringKeyCollision = Self(1106, "stringKeyCollision")
    /// N1107: what is called doesn't fit where it is called.
    static let wrongCallee = Self(1107, "wrongCallee")
    /// N1108: a modifier the language doesn't have.
    static let unknownModifier = Self(1108, "unknownModifier")
    /// N1109: two properties or entries that exclude each other, or a property its endpoint doesn't take.
    static let exclusiveProperties = Self(1109, "exclusiveProperties")
    /// N1110: a name nothing reads.
    static let unreadName = Self(1110, "unreadName")
    /// N1201: an interpolation outside text.
    static let interpolationNotText = Self(1201, "interpolationNotText")
    /// N1202: a `match` that doesn't match every case.
    static let missingCase = Self(1202, "missingCase")
    /// N1203: an arm whose case an arm above matches.
    static let unreachableCase = Self(1203, "unreachableCase")
    /// N1204: an assignment to something that isn't state.
    static let notAssignable = Self(1204, "notAssignable")
    /// N1205: an effect outside an action statement.
    static let effectOutsideAction = Self(1205, "effectOutsideAction")
    /// N1206: `await` on an effect that finishes at once, none on one that finishes later, or `try` without `await`.
    static let awaitMismatch = Self(1206, "awaitMismatch")
    /// N1207: a translation whose placeholders don't fit its text.
    static let placeholderMismatch = Self(1207, "placeholderMismatch")
    /// N1208: words given to a `string` parameter that reaches a text place.
    static let untranslatedWords = Self(1208, "untranslatedWords")
}

// MARK: - Constructs a later revision defines (spec 10.1)

extension DiagnosticCode {
    /// N1901: a construct whose meaning a later revision defines.
    static let notYetSupported = Self(1901, "notYetSupported")
}
