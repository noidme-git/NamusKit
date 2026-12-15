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

/// One piece of state, for tracking which ones a remote value bounds: app state by its path alone, screen state by
/// its screen and path.
struct StateKey: Hashable, Sendable {
    /// The screen whose state it is; nil for app state.
    let screen: Identifier?
    let path: StatePath

    /// The state `path` names where `scope` is.
    init(_ path: StatePath, in scope: NodeScope) {
        screen = path.scope == .screen ? scope.screen?.id : nil
        self.path = path
    }
}

/// The validator's whole-app pass: it resolves every reference, type-checks every formula and node, follows
/// sensitive values, and computes navigation, against the vocabulary.
///
/// Parameters receiving a sensitive value, and the state and parameters a remote value bounds, are found by repeating
/// the pass until nothing new is found, since such a value can travel through several screens' parameters and
/// pieces of state; only the last pass records diagnostics.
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
    /// The state known to be bounded by a remote value, and the state this pass found: state a control binds under a
    /// remote limit, and state written from such a value.
    var boundedState: Set<StateKey> = []
    var discoveredBoundedState: Set<StateKey> = []
    /// The parameters known to receive a value a remote value bounds, and those this pass found.
    var boundedParameters: Set<ParameterKey> = []
    var discoveredBoundedParameters: Set<ParameterKey> = []
    /// The named action lists of each screen that run from an event that isn't a person's own.
    var nonUserLists: [Identifier: Set<Identifier>] = [:]
    /// The data of each screen whose value is sensitive as a whole: its source's or endpoint's declaration says so,
    /// or the screen's request of it sends a sensitive value. Set by each pass; the last one's is the app's.
    var sensitiveData: [Identifier: Set<Identifier>] = [:]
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

        // Find the parameters that receive sensitive values, and the state and parameters a remote value bounds,
        // then check once more, recording. Each pass only adds to finite sets, so the search ends; stopping it
        // early would leave a value unfollowed.
        isRecording = false
        while true {
            discoveredSensitive = []
            discoveredBoundedState = []
            discoveredBoundedParameters = []
            checkScreensAndFragments()
            guard !discoveredSensitive.isSubset(of: sensitiveParameters)
                || !discoveredBoundedState.isSubset(of: boundedState)
                || !discoveredBoundedParameters.isSubset(of: boundedParameters) else { break }
            sensitiveParameters.formUnion(discoveredSensitive)
            boundedState.formUnion(discoveredBoundedState)
            boundedParameters.formUnion(discoveredBoundedParameters)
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
            bundledContent: bundledContent,
            sensitiveData: sensitiveData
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

    /// Reports `written`, a name nothing declares where `names` are, with the declared names nearest it as the
    /// diagnostic's candidates, and the nearest named in the message when it's a near miss.
    mutating func report(
        _ code: Diagnostic.Code,
        file: String,
        at pointer: JSONPointer,
        _ message: String,
        naming written: String,
        among names: some Sequence<String>
    ) {
        guard isRecording else { return }
        let candidates = Diagnostic.candidates(for: written, among: names)
        var text = message
        if let nearest = candidates.first, Diagnostic.isNearMiss(nearest, of: written) {
            text += " Did you mean \(nearest)?"
        } else if !candidates.isEmpty {
            text += " The nearest names are: \(candidates.joined(separator: ", "))."
        }
        diagnostics.append(Diagnostic(code, file: file, at: pointer, text, candidates: candidates))
    }

    /// Every endpoint, as an action names it: `<data file>.<endpoint>`.
    var endpointNames: [String] {
        project.dataFiles.flatMap { id, file in file.value.endpoints.keys.map { "\(id).\($0)" } }
    }

    /// Every source, as a screen names it: `<data file>.<source>`.
    var sourceNames: [String] {
        project.dataFiles.flatMap { id, file in file.value.sources.keys.map { "\(id).\($0)" } }
    }

    // MARK: Contexts

    /// What every formula may read: app state, settings and the environment. Its remote paths are the remote
    /// settings, which a remote value sets, and the app state a remote value bounds.
    var appContext: FormulaContext {
        var context = FormulaContext(roots: [
            "app": TypedValue(.record("#app")),
            "settings": TypedValue(.record("#settings")),
            "env": TypedValue(.record("#env"))
        ])
        for key in remoteSettings { context.remotePaths["settings.\(key)"] = .chosen }
        for state in boundedState where state.path.scope == .app {
            context.remotePaths[state.path.description] = .bounded
        }
        return context
    }

    /// What a screen's formulas may read, with the screen state and parameters a remote value bounds.
    func context(of screen: ScreenDefinition, includesData: Bool = true) -> FormulaContext {
        var context = appContext
        context.roots["screen"] = TypedValue(.record("#screen.\(screen.id)"))
        context.roots["params"] = TypedValue(.record(Owner.screen(screen.id).parametersRecord))
        if includesData { context.roots["data"] = TypedValue(.record("#data.\(screen.id)")) }
        for state in boundedState where state.path.scope == .screen && state.screen == screen.id {
            context.remotePaths[state.path.description] = .bounded
        }
        addBoundedParameters(of: .screen(screen.id), to: &context)
        return context
    }

    /// What a fragment's formulas may read: its parameters, app state, settings and the environment.
    func context(of fragment: FragmentDefinition) -> FormulaContext {
        var context = appContext
        context.roots["params"] = TypedValue(.record(Owner.fragment(fragment.id).parametersRecord))
        addBoundedParameters(of: .fragment(fragment.id), to: &context)
        return context
    }

    /// Marks the parameters of `owner` that receive a value a remote value bounds.
    private func addBoundedParameters(of owner: Owner, to context: inout FormulaContext) {
        for parameter in boundedParameters where parameter.owner == owner {
            context.remotePaths["params.\(parameter.name)"] = .bounded
        }
    }
}
