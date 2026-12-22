import Foundation
import Testing

/// The arrows between the package's targets, checked on every test run: a kit imports only kits in its own layer of
/// docs/KITS.md or below, and only test targets and the kits made for tests import a kit made for tests; and each
/// target in Package.swift declares the kits it imports, and imports the kits it declares, so none builds only because
/// another kit brought its dependency along.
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
/// says each target depends on.
enum KitImports {
    /// Each kit's layer in the Layers table of docs/KITS.md `map`, as a rank: 0 for the bottom row, and higher above.
    static func layers(inKitMap map: String) -> [String: Int] {
        let lines = map.split(separator: "\n", omittingEmptySubsequences: false)
        let rows = lines.drop { $0 != "## Layers" }.dropFirst().prefix { !$0.hasPrefix("## ") }
            .map { line in
                line.split(separator: "|", omittingEmptySubsequences: false).map {
                    $0.trimmingCharacters(in: .whitespaces)
                }
            }
            .filter { $0.count == 4 && $0[1] != "Layer" && !$0[1].hasPrefix("-") }
        var layers: [String: Int] = [:]
        for (index, row) in rows.enumerated() {
            for kit in row[2].split(separator: ",") {
                layers["NamusKit" + kit.trimmingCharacters(in: .whitespaces)] = rows.count - 1 - index
            }
        }
        return layers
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
