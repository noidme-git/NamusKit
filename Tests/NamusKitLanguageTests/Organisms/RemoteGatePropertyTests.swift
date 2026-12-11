import Foundation
import Testing
@testable import NamusKitLanguage

/// The remote gate fails closed. For every kind of node the vocabulary has, every place a value is written in it and
/// every shape a remote read takes, the test builds a node that holds a guarded effect (a navigation) and validates
/// it: the node is refused unless the read is on the gate's allowlist, and let through only when it is.
///
/// - Places: the node's `if`, `disabled`, `concealed` and `skeleton`, its surface, its `a11y` label, hint, value and
///   action name, each value property its component declares, a property nothing declares, and, for a `Fragment`
///   node, each parameter of the fragment it names.
/// - Shapes: a remote value read as it is, inside a formula (a conditional, an index), inside words, with a
///   fallback, and through a fragment's parameter and nested fragments, for both a value a remote setting chose and
///   one a remote limit bounds.
struct RemoteGatePropertyTests {
    // MARK: The generated cases

    /// Every component in the vocabulary, the language's own included.
    static let kinds: [String] = (TestVocabulary.components + ComponentSchema.builtIn).map(\.type.rawValue)

    @Test(arguments: kinds)
    func theGateNeverFailsOpen(kind: String) throws {
        let schema = try #require(TestVocabulary.standard.components.values.first { $0.type.rawValue == kind })
        var failures: [String] = []
        var cases = 0
        for route in Route.allCases {
            for place in Place.all(for: schema) {
                guard let reads = Self.reads(at: place, bounded: route.boundedValue) else {
                    failures.append("\(kind) \(place): no filler for \(place.type); add one to the fixture")
                    continue
                }
                for read in reads {
                    cases += 1
                    let node = Self.probe(kind: kind, place: place, read: read)
                    let isGated = Self.project(route: route, probe: node).hasGateDiagnostic
                    if isGated == read.isAllowlisted {
                        failures.append(
                            "\(kind) \(place) \(read.label) \(route): \(isGated ? "gated" : "let through")"
                        )
                    }
                }
            }
        }
        #expect(cases > 0)
        #expect(failures.isEmpty, "\(failures.count) of \(cases) cases: \(failures.prefix(12))")
    }

    @Test func everyFieldOfANodeIsKnownToTheGate() {
        // A field added to a node, its modifiers or its accessibility is a new place a remote value could be
        // written: add it to `Linker.remoteValues(in:schema:context:)`, then to this list.
        let node = Node(type: "VStack")
        #expect(Self.labels(of: node) == [
            "type", "id", "condition", "properties", "modifiers", "accessibility", "events", "children", "slots",
            "fallbackStorage"
        ])
        #expect(Self.labels(of: node.modifiers) == [
            "padding", "surface", "frame", "disabled", "concealed", "skeleton", "isPrivacySensitive",
            "legibilityScrim", "componentTokens"
        ])
        #expect(Self.labels(of: node.accessibility) == [
            "label", "hint", "value", "isHidden", "isHeader", "combinesChildren", "sortPriority", "actions"
        ])
    }

    private static func labels(of value: Any) -> [String] {
        Mirror(reflecting: value).children.compactMap(\.label)
    }

    // MARK: Routes

    /// Where the probe sits, and so what a remote limit bounds there.
    enum Route: CaseIterable, CustomStringConvertible {
        /// In the screen, beside the stepper whose remote limit bounds `screen.quantity`.
        case screen
        /// In a fragment the screen inserts, given `screen.quantity` as its parameter `q`.
        case fragment
        /// In a fragment another fragment inserts, given `q` on through both.
        case nestedFragments

        /// The value a remote limit bounds where the probe is.
        var boundedValue: String { self == .screen ? "screen.quantity" : "params.q" }

        var description: String {
            switch self {
            case .screen: "in the screen"
            case .fragment: "in a fragment"
            case .nestedFragments: "in nested fragments"
            }
        }
    }

    // MARK: Places

    /// Where in a node the remote read is written.
    enum Place: CustomStringConvertible {
        case condition
        case guardModifier(String)
        case surface
        case accessibility(String)
        case actionName
        case property(ComponentSchema.Property)
        case undeclared
        case parameter(String, ValueType)

        /// The type a value written here has.
        var type: ValueType {
            switch self {
            case .condition, .guardModifier, .undeclared: .bool
            case .surface: .string
            case .accessibility, .actionName: .text
            case .property(let property): property.type
            case .parameter(_, let type): type
            }
        }

        /// Where the place is written in a node's JSON: the part (empty for the node itself) and the key; an
        /// action's name is written with its action.
        var key: (part: String, key: String) {
            switch self {
            case .condition: ("", "if")
            case .guardModifier(let name): ("modifiers", name)
            case .surface: ("modifiers", "surface")
            case .accessibility(let name): ("a11y", name)
            case .actionName: ("action", "name")
            case .property(let property): ("props", property.name.rawValue)
            case .undeclared: ("props", "probe")
            case .parameter(let name, _): ("props", name)
            }
        }

        /// Whether the place holds words.
        var isWords: Bool { type.unwrapped == .text }

        /// Whether the place is the name of an accessibility action.
        var isActionName: Bool {
            if case .actionName = self { true } else { false }
        }

        /// Whether the place is an argument to a fragment's parameter.
        var isParameter: Bool {
            if case .parameter = self { true } else { false }
        }

        /// Every place in a node of the kind `schema` describes.
        static func all(for schema: ComponentSchema) -> [Place] {
            var places: [Place] = [.condition, .surface, .actionName, .undeclared]
            places += ["disabled", "concealed", "skeleton"].map(Place.guardModifier)
            places += ["label", "hint", "value"].map(Place.accessibility)
            places += schema.properties.filter { $0.input == .value }.map(Place.property)
            if schema.type == .fragment {
                places += RemoteGatePropertyTests.targetParameters.map { Place.parameter($0.key, $0.value) }
            }
            return places
        }

        var description: String {
            switch self {
            case .condition: "if"
            case .guardModifier(let name): name
            case .surface: "surface"
            case .accessibility(let name): "a11y.\(name)"
            case .actionName: "a11y action name"
            case .property(let property): "property \(property.name): \(property.type)"
            case .undeclared: "undeclared property"
            case .parameter(let name, let type): "parameter \(name): \(type)"
            }
        }
    }
}

extension RemoteGatePropertyTests {
    // MARK: Reads

    /// One remote read written at a place: its JSON, whether it gives the node a fallback, and whether the gate's
    /// allowlist lets it through.
    struct Read {
        let value: Any
        let label: String
        var hasFallback = false
        let isAllowlisted: Bool
    }

    /// Every shape of remote read at `place`, where `bounded` is the value a remote limit bounds; nil when the
    /// fixture has no value of the place's type to build one from.
    static func reads(at place: Place, bounded: String) -> [Read]? {
        let type = place.type.unwrapped
        guard let filler = filler(for: place) else { return nil }
        var reads: [Read] = []
        // Read as it is: words only show, and a bounded argument is followed into the fragment.
        if let chosen = chosenSetting(of: type) {
            reads.append(Read(value: formula(chosen), label: "a setting read as it is", isAllowlisted: place.isWords))
            reads.append(Read(
                value: formula(chosen), label: "a setting read as it is, with a fallback", hasFallback: true,
                isAllowlisted: false
            ))
        }
        if type == .integer {
            reads.append(Read(
                value: formula(bounded), label: "a bounded value read as it is", isAllowlisted: place.isParameter
            ))
        }
        // Inside a formula, which can fail.
        reads.append(Read(
            value: formula("settings.isEnabled ? \(filler) : \(filler)"), label: "a setting in a conditional",
            isAllowlisted: false
        ))
        reads.append(Read(
            value: formula("\(bounded) > 5 ? \(filler) : \(filler)"), label: "a bounded value in a conditional",
            isAllowlisted: false
        ))
        if type == .string || type == .text {
            reads.append(Read(value: formula("app.names[settings.limit]"), label: "a setting as an index",
                              isAllowlisted: false))
            reads.append(Read(value: formula("app.names[\(bounded)]"), label: "a bounded value as an index",
                              isAllowlisted: false))
        }
        // Inside words.
        if place.isWords {
            reads += [
                Read(value: words("home.name", "settings.greeting"), label: "words of a setting", isAllowlisted: true),
                Read(value: words("home.count", bounded), label: "words of a bounded value", isAllowlisted: true),
                Read(value: words("home.name", "app.names[settings.limit]"), label: "words of an index",
                     isAllowlisted: false),
                Read(value: words("home.name", "app.names[\(bounded)]"), label: "words of a bounded index",
                     isAllowlisted: false),
                Read(value: words("home.name", "settings.isEnabled ? app.label : app.label"),
                     label: "words of a conditional", isAllowlisted: false)
            ]
        }
        return reads
    }

    /// A remote setting of `type`, read as it is; nil when the fixture declares none.
    static func chosenSetting(of type: ValueType) -> String? {
        switch type {
        case .bool: "settings.isEnabled"
        case .integer: "settings.limit"
        case .string, .text: "settings.greeting"
        default: nil
        }
    }

    /// A value of the place's type that no remote value reaches, from the fixture's app state.
    static func filler(for place: Place) -> String? {
        if case .surface = place { return "'card'" }
        let type = place.type.unwrapped
        if case .list = type { return "app.names" }
        return [
            "bool": "app.flag", "integer": "app.count", "number": "app.ratio", "string": "app.label",
            "text": "app.label", "id": "app.ident", "date": "app.when", "money": "app.price", "image": "app.picture",
            "Availability": "app.stock", "DeliveryStatus": "app.delivery"
        ][type.description]
    }

    static func formula(_ text: String) -> [String: Any] { ["=": text] }

    static func words(_ key: String, _ argument: String) -> [String: Any] {
        ["string": key, "args": [formula(argument)]]
    }

    // MARK: Nodes

    /// A navigation, the guarded effect every probe holds.
    static var navigation: [[String: Any]] { [["do": "navigate.push", "screen": "home"]] }

    /// The probe: a node of `kind` with `read` written at `place`, holding a navigation; a `Fragment` node holds it
    /// in the fragment it inserts, `target`.
    static func probe(kind: String, place: Place, read: Read) -> [String: Any] {
        var parts: [String: [String: Any]] = ["": ["type": kind], "props": [:], "modifiers": [:], "a11y": [:]]
        let (part, key) = place.key
        parts[part, default: [:]][key] = read.value
        let isFragment = kind == ComponentType.fragment.rawValue
        if isFragment { parts["props", default: [:]]["fragment"] = "target" }
        // A `Fragment` node holds its navigation in the fragment it inserts, so that's what the gate must cover;
        // it gets an action of its own only when the action's name is the place.
        if !isFragment || place.isActionName {
            let name = place.isActionName ? read.value : ["string": "home.title"]
            parts["a11y", default: [:]]["actions"] = [["name": name, "do": navigation]]
        }
        var node = parts[""] ?? [:]
        if read.hasFallback {
            node["fallback"] = ["type": "Text", "props": ["text": ["string": "home.title"]]]
        }
        for part in ["props", "modifiers", "a11y"] { node[part] = parts[part] }
        return node
    }

    /// The parameters of `target`, the fragment a `Fragment` probe inserts: one of each kind.
    static let targetParameters: [String: ValueType] = [
        "pBool": .bool, "pInteger": .integer, "pString": .string, "pNames": .list(.string), "pMaybe": .optional(.bool),
        "pPrice": .money
    ]

    /// The project with the probe placed along `route`.
    static func project(route: Route, probe: [String: Any]) -> TestProject {
        let stepper: [String: Any] = [
            "type": "Stepper",
            "props": [
                "label": ["string": "home.title"], "value": ["bind": "screen.quantity"], "minimum": 1,
                "maximum": formula("settings.limit")
            ]
        ]
        let inserted: [String: Any] = switch route {
        case .screen: probe
        case .fragment: fragmentNode("host", giving: "screen.quantity")
        case .nestedFragments: fragmentNode("outer", giving: "screen.quantity")
        }
        let target: [String: Any] = [
            "type": "VStack",
            "a11y": ["actions": [["name": ["string": "home.title"], "do": navigation]]]
        ]
        var project = fixture
            .home(
                extra: #""state": { "quantity": { "type": "integer", "initial": 1 } },"#,
                body: json(["type": "VStack", "children": [stepper, inserted]])
            )
            .with(
                "fragments/target.namus.json",
                fragment("target", parameters: targetParameters.mapValues(\.description), body: target)
            )
        if route != .screen {
            project = project.with(
                "fragments/host.namus.json", fragment("host", parameters: ["q": "integer"], body: probe)
            )
        }
        if route == .nestedFragments {
            project = project.with(
                "fragments/outer.namus.json",
                fragment("outer", parameters: ["q": "integer"], body: fragmentNode("host", giving: "params.q"))
            )
        }
        return project
    }

    static func fragmentNode(_ id: String, giving bounded: String) -> [String: Any] {
        ["type": "Fragment", "props": ["fragment": id, "q": formula(bounded)]]
    }

    static func fragment(_ id: String, parameters: [String: String], body: [String: Any]) -> String {
        json(["namus": "0.1", "kind": "fragment", "id": id, "params": parameters, "body": body])
    }

    static func json(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    /// A project with remote settings of each kind the reads use, and app state of every type the vocabulary's
    /// properties take, which no remote value reaches; money and an image start as null, since state starts from a
    /// literal that isn't an object.
    static let fixture: TestProject = TestProject.minimal
        .manifest(
            adding: #"""
                "capabilities": ["api.send"],
                "backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } },
                "state": {
                  "flag": { "type": "bool", "initial": false },
                  "count": { "type": "integer", "initial": 1 },
                  "ratio": { "type": "number", "initial": 0.5 },
                  "label": { "type": "string", "initial": "" },
                  "names": { "type": "list<string>", "initial": [] },
                  "ident": { "type": "id", "initial": "a1" },
                  "when": { "type": "date", "initial": "2026-12-11T09:30:00Z" },
                  "price": { "type": "money?", "initial": null },
                  "picture": { "type": "image?", "initial": null },
                  "stock": { "type": "Availability", "initial": "inStock" },
                  "delivery": { "type": "DeliveryStatus", "initial": "sent" } },
                "settings": "settings"
                """#
        )
        .with(
            "settings.namus.json",
            #"""
            { "namus": "0.1", "kind": "settings", "id": "settings",
              "values": {
                "isEnabled": { "type": "bool", "default": false, "remote": true },
                "limit": { "type": "integer", "default": 5, "range": [1, 9], "remote": true },
                "greeting": { "type": "string", "default": "", "maxLength": 40, "remote": true } },
              "remote": {
                "endpoint": "notes.list", "signedBy": "XGHOI0vRkvsO7pRCfAVIkPHCerTFY-i88iyrbYUa7I0",
                "refresh": "PT6H" } }
            """#
        )
        .adding(words: ["home.name": "%@", "home.count": "%lld items"])
}

extension TestProject {
    /// Whether validation refuses a guarded effect a remote value would gate; a value only refused where it's
    /// carried as an argument doesn't count.
    var hasGateDiagnostic: Bool {
        diagnostics().contains { $0.code == .remoteSettingGatesFeature && $0.message.contains("can't decide") }
    }
}
