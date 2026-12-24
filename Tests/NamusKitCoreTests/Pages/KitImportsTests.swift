import Foundation
import Testing

/// The arrows between the package's targets, checked on every test run: a kit imports only kits in its own layer of
/// docs/KITS.md or below, and only test targets and the kits made for tests import a kit made for tests; and each
/// target in Package.swift declares the kits it imports, and imports the kits it declares, so none builds only because
/// another kit brought its dependency along. The map the layers come from holds every kit twice, in its Layers table
/// and in its table of kits, which the documentation site lists the kits from, so the two are checked to agree.
///
/// It reads the whole package, every kit, so it sits with the highest level.
struct KitImportsTests {
    // MARK: The package

    @Test("Every kit imports only kits in its own layer or below")
    func arrowsPointDown() throws {
        let layers = KitImports.layers(inKitMap: try Self.kitMap())
        #expect(layers.isEmpty == false)
        var problems: [String] = []
        for (kit, imported) in try Self.kitImports() {
            guard let layer = layers[kit] else {
                problems.append("\(kit) has no layer")
                continue
            }
            for other in imported.sorted() {
                guard let otherLayer = layers[other] else {
                    problems.append("\(kit) imports \(other), which has no layer")
                    continue
                }
                if otherLayer > layer {
                    problems.append("\(kit) imports \(other), a layer above it")
                }
            }
        }
        #expect(problems == [])
    }

    @Test("Only test targets and the kits made for tests import a kit made for tests")
    func onlyTestsImportTheKitsMadeForThem() throws {
        let problems = try Self.kitImports().flatMap { kit, imported in
            imported.filter(KitImports.isMadeForTests).sorted().compactMap { other in
                KitImports.isMadeForTests(kit) ? nil : "\(kit) imports \(other)"
            }
        }
        #expect(problems == [])
    }

    @Test("Every target declares the kits it imports, and imports the kits it declares")
    func dependenciesAreTheImports() throws {
        let manifest = try String(contentsOf: PackageLayoutTests.root.appending(path: "Package.swift"), encoding: .utf8)
        let declared = KitImports.dependencies(inManifest: manifest)
        #expect(declared.isEmpty == false)
        var problems: [String] = []
        for (target, dependencies) in declared.sorted(by: { $0.key < $1.key }) {
            guard let folder = Self.folder(of: target) else { continue }
            let imported = try KitImports.imports(inFolder: folder).subtracting([target])
            problems += imported.subtracting(dependencies).sorted().map { "\(target) imports \($0) undeclared" }
            problems += dependencies.subtracting(imported).sorted().map { "\(target) declares \($0) unimported" }
        }
        #expect(problems == [])
    }

    @Test("ListingsUI carries offers in ChatUI's records, never through a messaging backend")
    func listingsUIImportsChatUIButNotMessaging() throws {
        let imported = try #require(try Self.kitImports().first { $0.kit == "NamusKitListingsUI" }).imported
        #expect(imported.contains("NamusKitChatUI"))
        #expect(imported.contains("NamusKitMessaging") == false)
    }

    @Test("Every kit has one row in the map's table of kits, in the layer the Layers table gives it")
    func everyKitHasItsRow() throws {
        let kits = try PackageLayout.folders(in: PackageLayoutTests.root.appending(path: "Sources"))
        #expect(kits.isEmpty == false)
        let problems = KitImports.rowProblems(of: kits, inKitMap: try Self.kitMap())
        #expect(problems == [])
    }

    // MARK: The check

    @Test("The layers are read from the Layers table, the top row highest")
    func layersFromTheTable() {
        let map = """
            # The map

            ## Layers

            Arrows point down only.

            | Layer | Kits |
            |---|---|
            | Screens | ChatUI, PlacesUI |
            | Base | Core |

            ## The kits

            | # | Kit (product) | Layer |
            |---|---|---|
            | 1 | NamusKitCore | Base |
            """
        #expect(KitImports.layers(inKitMap: map) == ["NamusKitChatUI": 1, "NamusKitPlacesUI": 1, "NamusKitCore": 0])
    }

    @Test("A kit with no row, two rows, or a row in another layer than the Layers table's is a problem")
    func rowProblems() {
        let map = """
            ## Layers

            | Layer | Kits |
            |---|---|
            | Screens | ChatUI |
            | Base | Core, Wire |

            ## The kits

            | # | Kit (product) | Layer | What it gives an app | Wave |
            |---|---|---|---|---|
            | 1 | NamusKitCore | Base | logging | 1 |
            | 2 | NamusKitChatUI | Base | wiring | 5 |
            | 3 | NamusKitChatUI | Screens | wiring | 5 |
            | 4 | NamusKitMesh | Network | a mesh, planned: the site lists it as coming | 3 |
            """
        #expect(KitImports.rowProblems(of: ["NamusKitCore", "NamusKitWire", "NamusKitChatUI"], inKitMap: map) == [
            "NamusKitChatUI has 2 rows in The kits",
            "NamusKitChatUI's row gives it Base, the Layers table Screens",
            "NamusKitWire has no row in The kits"
        ])
    }

    @Test("Imports of kits are found in every form, and commented-out ones aren't imports")
    func importsInEveryForm() {
        // Line by line, so this file's own lines don't read as imports.
        let source = [
            "import Foundation",
            "import NamusKitCore",
            "@testable import NamusKitCalls",
            "    @_exported import NamusKitCoreTesting",
            "public import NamusKitWire // the frames",
            "import struct NamusKitIdentity.Signature",
            "// import NamusKitUI",
            "/// Pass a value from `import NamusKitMedia`.",
            #"let note = "import NamusKitSync""#
        ].joined(separator: "\n")
        #expect(KitImports.imports(in: source) == [
            "NamusKitCore", "NamusKitCalls", "NamusKitCoreTesting", "NamusKitWire", "NamusKitIdentity"
        ])
    }

    @Test("A target's kits are read from the manifest, other packages' products left out")
    func dependenciesFromTheManifest() {
        let manifest = """
            .target(name: "NamusKitCore"),
            .target(name: "NamusKitNostr", dependencies: ["NamusKitCore", .product(name: "P256K", package: "p")]),
            .testTarget(
                name: "NamusKitNostrTests",
                dependencies: ["NamusKitNostr", "NamusKitCore"],
                exclude: ["Organisms/Goldens"]
            ),
            .target(name: "NamusKitUI", dependencies: ["NamusKitCore"], resources: [.process("Resources")]),
            """
        #expect(KitImports.dependencies(inManifest: manifest) == [
            "NamusKitCore": [],
            "NamusKitNostr": ["NamusKitCore"],
            "NamusKitNostrTests": ["NamusKitNostr", "NamusKitCore"],
            "NamusKitUI": ["NamusKitCore"]
        ])
    }

    @Test("The kits made for tests are the ones named for testing")
    func kitsMadeForTests() {
        #expect(KitImports.isMadeForTests("NamusKitTesting"))
        #expect(KitImports.isMadeForTests("NamusKitCoreTesting"))
        #expect(KitImports.isMadeForTests("NamusKitRendererTesting"))
        #expect(KitImports.isMadeForTests("NamusKitCore") == false)
    }

    // MARK: Reading the package

    /// docs/KITS.md.
    static func kitMap() throws -> String {
        try String(contentsOf: PackageLayoutTests.root.appending(path: "docs/KITS.md"), encoding: .utf8)
    }

    /// The kits each kit imports, by kit, leaving out itself.
    static func kitImports() throws -> [(kit: String, imported: Set<String>)] {
        let sources = PackageLayoutTests.root.appending(path: "Sources")
        return try PackageLayout.folders(in: sources).sorted().map { kit in
            (kit, try KitImports.imports(inFolder: sources.appending(path: kit)).subtracting([kit]))
        }
    }

    /// The folder of the target named `target`, under Sources or Tests, or nil when the package doesn't hold it.
    static func folder(of target: String) -> URL? {
        ["Sources", "Tests"].lazy
            .map { PackageLayoutTests.root.appending(path: $0).appending(path: target) }
            .first { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) }
    }
}

/// Reads the arrows between targets: the layers docs/KITS.md sets, the kits a file imports, and the kits Package.swift
/// says each target depends on; and checks the map's two lists of kits agree.
enum KitImports {
    /// Each kit's layer in the Layers table of docs/KITS.md `map`, as a rank: 0 for the bottom row, and higher above.
    static func layers(inKitMap map: String) -> [String: Int] {
        let rows = layerRows(inKitMap: map)
        var layers: [String: Int] = [:]
        for (index, row) in rows.enumerated() {
            for kit in row.kits {
                layers[kit] = rows.count - 1 - index
            }
        }
        return layers
    }

    /// What's wrong with the rows docs/KITS.md `map` gives `kits` in its table of kits, the one the documentation site
    /// lists the kits from: a kit with no row, or with more than one, and a row in another layer than the Layers
    /// table's. A row for a kit the package doesn't hold yet is no problem: the site lists it as coming.
    static func rowProblems(of kits: Set<String>, inKitMap map: String) -> [String] {
        var layerOf: [String: String] = [:]
        for row in layerRows(inKitMap: map) {
            for kit in row.kits {
                layerOf[kit] = row.layer
            }
        }
        // Each row: the number, the kit, its layer, what it gives an app, and its wave.
        let rows = table(under: "The kits", inKitMap: map).filter { $0.count >= 3 }
        var problems: [String] = []
        for kit in kits.sorted() {
            let own = rows.filter { $0[1] == kit }
            if own.isEmpty {
                problems.append("\(kit) has no row in The kits")
            } else if own.count > 1 {
                problems.append("\(kit) has \(own.count) rows in The kits")
            }
            for row in own where row[2] != layerOf[kit] {
                problems.append("\(kit)'s row gives it \(row[2]), the Layers table \(layerOf[kit] ?? "no layer")")
            }
        }
        return problems
    }

    /// The rows of the Layers table of docs/KITS.md `map`, the top row first: each layer and its kits, by module name.
    private static func layerRows(inKitMap map: String) -> [(layer: String, kits: [String])] {
        table(under: "Layers", inKitMap: map).filter { $0.count == 2 }.map { row in
            let kits = row[1].split(separator: ",").map { "NamusKit" + $0.trimmingCharacters(in: .whitespaces) }
            return (layer: row[0], kits: kits)
        }
    }

    /// The body rows of the first table under `## heading` in docs/KITS.md `map`, each as its cells, without the
    /// header row and the rule below it.
    private static func table(under heading: String, inKitMap map: String) -> [[String]] {
        let section = map.split(separator: "\n", omittingEmptySubsequences: false)
            .drop { $0 != "## \(heading)" }.dropFirst()
            .prefix { !$0.hasPrefix("## ") }
        return section.drop { !$0.hasPrefix("|") }.prefix { $0.hasPrefix("|") }.dropFirst(2).map { line in
            var cells = line.trimmingCharacters(in: .whitespaces).dropFirst()
            if cells.hasSuffix("|") {
                cells = cells.dropLast()
            }
            return cells.split(separator: "|", omittingEmptySubsequences: false).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
        }
    }

    /// The kits imported in `source`, by module name: plain, `@testable` and `@_exported` imports, imports with an
    /// access level, and imports of one declaration. Commented-out imports aren't imports.
    static func imports(in source: String) -> Set<String> {
        let pattern = #/
            \s* (@\w+ \s+)* ((public|package|internal|fileprivate|private) \s+)?
            import \s+ ((struct|class|enum|protocol|actor|func|var|let|typealias) \s+)? (?<kit>NamusKit\w+)
            /#
        return Set(source.split(separator: "\n").compactMap { line in
            // Most lines import nothing, and are left before the slower pattern runs.
            guard line.contains("import"), line.contains("NamusKit") else { return nil }
            return line.prefixMatch(of: pattern).map { String($0.output.kit) }
        })
    }

    /// The kits imported in the Swift files in `folder` and the folders below it.
    static func imports(inFolder folder: URL) throws -> Set<String> {
        try PackageLayout.files(in: folder).filter { $0.hasSuffix(".swift") }.reduce(into: []) { imported, path in
            imported.formUnion(imports(in: try String(contentsOf: folder.appending(path: path), encoding: .utf8)))
        }
    }

    /// The targets each target in `manifest` depends on, by target name, leaving out other packages' products.
    static func dependencies(inManifest manifest: String) -> [String: Set<String>] {
        var dependencies: [String: Set<String>] = [:]
        for call in manifest.matches(of: #/\.(target|testTarget)\(/#) {
            let target = bracketed(in: manifest[...], from: call.range.upperBound, closing: ")")
            guard let name = target.firstMatch(of: #/name:\s*"(?<name>[^"]+)"/#)?.output.name else { continue }
            var kits: Set<String> = []
            if let list = target.firstMatch(of: #/dependencies:\s*\[/#) {
                let names = bracketed(in: target, from: list.range.upperBound, closing: "]")
                    .replacing(#/\.product\([^)]*\)/#, with: "")
                kits = Set(names.matches(of: #/"(?<kit>[^"]+)"/#).map { String($0.output.kit) })
            }
            dependencies[String(name)] = kits
        }
        return dependencies
    }

    /// Whether `kit` is made for tests, which only test targets and other kits made for tests import: its name ends
    /// in "Testing".
    static func isMadeForTests(_ kit: String) -> Bool {
        kit.hasSuffix("Testing")
    }

    /// The text of `text` from `start` up to the `closing` bracket that ends the one opened just before `start`,
    /// leaving brackets inside string literals alone.
    private static func bracketed(in text: Substring, from start: String.Index, closing: Character) -> Substring {
        var depth = 0
        var isInString = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if character == "\"" {
                isInString.toggle()
            } else if !isInString {
                if "([".contains(character) {
                    depth += 1
                } else if ")]".contains(character) {
                    if depth == 0 && character == closing {
                        return text[start..<index]
                    }
                    depth -= 1
                }
            }
            index = text.index(after: index)
        }
        return text[start...]
    }
}
