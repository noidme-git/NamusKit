import Foundation

/// Whose node tree, state and parameters a check is about: a screen or a fragment.
enum Owner: Hashable, Sendable {
    case screen(Identifier)
    case fragment(Identifier)

    /// The name of the anonymous record that holds the owner's parameters.
    var parametersRecord: String {
        switch self {
        case .screen(let id): "#params.screen.\(id)"
        case .fragment(let id): "#params.fragment.\(id)"
        }
    }
}

/// One parameter of a screen or a fragment, for tracking which ones receive sensitive values.
struct ParameterKey: Hashable, Sendable {
    let owner: Owner
    let name: Identifier
}

/// The validator's whole-app pass: it resolves every reference, type-checks every formula and node, follows
/// sensitive values, and computes navigation, against the vocabulary.
///
/// Parameters receiving a sensitive value are found by repeating the pass until nothing new is found, since a
/// sensitive value can travel through several screens' parameters; only the last pass records diagnostics.
struct Linker {
    let project: ReadProject
    let manifest: Located<AppManifest>
    let vocabulary: Vocabulary
    let limits: Limits
    let configuration: BuildConfiguration

    private(set) var diagnostics: [Diagnostic] = []
    /// Whether this pass records diagnostics; the passes that only look for sensitive parameters don't.
    var isRecording = true

    var table = TypeTable()
    var records: [String: RecordType] = [:]
    var enumerations: [String: EnumerationType] = [:]
    var catalog: StringCatalog?
    var catalogPath: String?
    var bundledContent: [String: Value] = [:]
    var remoteSettings: Set<Identifier> = []

    // Collected by each pass over screens and fragments.
    var usedKeys: Set<String> = []
    var usedCapabilities: Set<QualifiedName> = []
    /// The screens each screen or fragment navigates to.
    var targets: [Owner: Set<Identifier>] = [:]
    /// How many times each screen or fragment inserts each fragment.
    var inserts: [Owner: [Identifier: Int]] = [:]
    /// The nodes each screen or fragment holds itself, without fragments inserted.
    var ownNodes: [Owner: Int] = [:]
    /// The node identifiers seen in the file being checked.
    var nodeIDs: Set<Identifier> = []
    /// The parameters known to receive sensitive values, and those this pass found.
    var sensitiveParameters: Set<ParameterKey> = []
    var discoveredSensitive: Set<ParameterKey> = []
    /// The named action lists of each screen that run from an event that isn't a person's own.
    var nonUserLists: [Identifier: Set<Identifier>] = [:]
    /// The fragments that insert themselves, directly or through others.
    var cyclicFragments: Set<Identifier> = []

    /// Whether the screen being checked has a title or a node marked as a header.
    var foundHeader = false
    /// How many nodes the app's screens hold, with fragments inserted; set once the pass has counted.
    var totalNodes = 0

    init(
        project: ReadProject,
        manifest: Located<AppManifest>,
        vocabulary: Vocabulary,
        limits: Limits,
        configuration: BuildConfiguration
    ) {
        self.project = project
        self.manifest = manifest
        self.vocabulary = vocabulary
        self.limits = limits
        self.configuration = configuration
    }

    // MARK: The pass

    mutating func link() {
        buildTypes()
        chooseCatalog()
        checkManifest()
        checkSettings()
        checkDataFiles()
        buildScopeTypes()
        collectRuns()
        checkFragmentGraph()

        // Find the parameters that receive sensitive values, then check once more, recording.
        isRecording = false
        for _ in 0..<16 {
            discoveredSensitive = []
            checkScreensAndFragments()
            guard !discoveredSensitive.isSubset(of: sensitiveParameters) else { break }
            sensitiveParameters.formUnion(discoveredSensitive)
        }
        isRecording = true
        checkScreensAndFragments()

        checkReachability()
        countNodes()
        checkStrings()
        checkCapabilitiesUsed()
    }

    /// The app, once the pass has found nothing wrong.
    func validatedApp(warnings: [Diagnostic]) -> ValidatedApp {
        ValidatedApp(
            manifest: manifest.value,
            screens: project.screens.mapValues(\.value),
            fragments: project.fragments.mapValues(\.value),
            themes: project.themes.mapValues(\.value),
            dataFiles: project.dataFiles.mapValues(\.value),
            settings: project.settings?.value,
            vocabulary: vocabulary,
            warnings: warnings,
            nodeCount: totalNodes,
            records: records,
            enumerations: enumerations,
            limits: limits,
            bundledContent: bundledContent
        )
    }

    mutating func checkScreensAndFragments() {
        usedKeys = []
        usedCapabilities = []
        targets = [:]
        inserts = [:]
        ownNodes = [:]
        buildParameterTypes()
        for id in project.screens.keys.sorted() {
            if let screen = project.screens[id] { check(screen) }
        }
        for id in project.fragments.keys.sorted() {
            if let fragment = project.fragments[id] { check(fragment) }
        }
    }

    // MARK: Reporting

    mutating func report(
        _ code: Diagnostic.Code,
        _ severity: Diagnostic.Severity = .error,
        file: String,
        at pointer: JSONPointer,
        _ message: String
    ) {
        guard isRecording else { return }
        diagnostics.append(Diagnostic(code, severity, file: file, at: pointer, message))
    }

    // MARK: Contexts

    /// What every formula may read: app state, settings and the environment. The remote settings are its remote
    /// paths.
    var appContext: FormulaContext {
        var context = FormulaContext(roots: [
            "app": TypedValue(.record("#app")),
            "settings": TypedValue(.record("#settings")),
            "env": TypedValue(.record("#env"))
        ])
        context.remotePaths = Set(remoteSettings.map { "settings.\($0)" })
        return context
    }

    /// What a screen's formulas may read.
    func context(of screen: ScreenDefinition, includesData: Bool = true) -> FormulaContext {
        var context = appContext
        context.roots["screen"] = TypedValue(.record("#screen.\(screen.id)"))
        context.roots["params"] = TypedValue(.record(Owner.screen(screen.id).parametersRecord))
        if includesData { context.roots["data"] = TypedValue(.record("#data.\(screen.id)")) }
        return context
    }

    /// What a fragment's formulas may read: its parameters, app state, settings and the environment.
    func context(of fragment: FragmentDefinition) -> FormulaContext {
        var context = appContext
        context.roots["params"] = TypedValue(.record(Owner.fragment(fragment.id).parametersRecord))
        return context
    }
}
