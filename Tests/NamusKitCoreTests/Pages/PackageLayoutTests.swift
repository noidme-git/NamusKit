import Foundation
import Testing

/// The package's folders, checked against docs/KITS.md on every test run: each kit's sources and tests sit in the
/// five levels, so a file at a kit's root or a sixth folder fails here instead of drifting in.
///
/// The check reads the whole package, every level of every kit, so it sits with the highest level.
struct PackageLayoutTests {
    /// The package's root, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Pages
        .deletingLastPathComponent() // NamusKitCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// Kits whose move into the five levels hasn't merged yet. Delete a kit's name as its move merges: a test below
    /// fails once a listed kit follows the layout, so the list can't outlive the move.
    static let movesInProgress: Set<String> = []

    /// A kit that follows the layout: code in three levels, and a placeholder keeping each of the other two.
    let tidy = [
        "Atoms/Value.swift",
        "Molecules/Codec.swift",
        "Organisms/Service.swift",
        "Organisms/Service+Sending.swift",
        "Templates/.gitkeep",
        "Pages/.gitkeep"
    ]

    // MARK: The package

    @Test("Every kit's sources and tests sit in the five levels")
    func kitsFollowTheLayout() throws {
        let kits = try PackageLayout.folders(in: Self.root.appending(path: "Sources"))
        #expect(kits.isEmpty == false)
        for kit in kits.subtracting(Self.movesInProgress).sorted() {
            #expect(try PackageLayout.sourceProblems(of: kit, in: Self.root) == [], "\(kit)")
            #expect(try PackageLayout.testProblems(of: kit, in: Self.root) == [], "\(kit)Tests")
        }
    }

    @Test("Sources holds one folder per kit, and Tests one per kit's tests, and nothing else")
    func oneFolderPerKit() throws {
        let sources = Self.root.appending(path: "Sources")
        let tests = Self.root.appending(path: "Tests")
        let kits = try PackageLayout.folders(in: sources)
        #expect(try PackageLayout.entries(in: sources) == kits)
        #expect(try PackageLayout.entries(in: tests) == Set(kits.map { "\($0)Tests" }))
    }

    @Test("A kit listed as moving doesn't follow the layout yet")
    func movesInProgressAreUnfinished() throws {
        let kits = try PackageLayout.folders(in: Self.root.appending(path: "Sources"))
        for kit in Self.movesInProgress.sorted() {
            #expect(kits.contains(kit), "\(kit) isn't a kit")
            let problems = try PackageLayout.sourceProblems(of: kit, in: Self.root)
                .union(PackageLayout.testProblems(of: kit, in: Self.root))
            #expect(problems.isEmpty == false, "\(kit) follows the layout now: remove it from movesInProgress")
        }
    }

    // MARK: The check

    @Test("A kit with every level, each holding code or a placeholder, has no problems")
    func tidyKit() {
        #expect(PackageLayout.problems(in: tidy, allowing: []) == [])
    }

    @Test("A level may group its files in folders of its own")
    func foldersInsideALevel() {
        let files = tidy + ["Atoms/Theme/Palette.swift", "Molecules/Formats/Record.swift"]
        #expect(PackageLayout.problems(in: files, allowing: []) == [])
    }

    @Test("The DocC catalogue and Resources sit beside the levels, without code")
    func catalogueAndResources() {
        let extras: Set = ["Kit.docc", "Resources"]
        let files = tidy + ["Kit.docc/Kit.md", "Kit.docc/Articles/Logging.md", "Resources/Localizable.xcstrings"]
        #expect(PackageLayout.problems(in: files, allowing: extras) == [])
        #expect(
            PackageLayout.problems(in: tidy + ["Resources/StringTests.swift"], allowing: extras)
                == [.codeOutsideLevels("Resources/StringTests.swift")]
        )
    }

    @Test("A file at a kit's root, or a folder beside the levels, is a problem")
    func strayFilesAndFolders() {
        let files = tidy + ["Loose.swift", "Helpers/A.swift", "Helpers/B.swift", "Kit.docc/Kit.md"]
        #expect(
            PackageLayout.problems(in: files, allowing: ["Resources"])
                == [.fileAtRoot("Loose.swift"), .folderOutsideLevels("Helpers"), .folderOutsideLevels("Kit.docc")]
        )
    }

    @Test("A kit that splits the levels with another holds only its own, and a level it gave away is a stray folder")
    func splitLevels() {
        let kit = ["Atoms/A.swift", "Molecules/.gitkeep", "Organisms/O.swift", "Templates/T.swift"]
        let below = PackageLayout.levels(of: "NamusKitUI")
        #expect(below == ["Atoms", "Molecules", "Organisms", "Templates"])
        #expect(PackageLayout.problems(in: kit, allowing: [], levels: below) == [])
        #expect(PackageLayout.problems(in: kit + ["Pages/P.swift"], allowing: [], levels: below)
            == [.folderOutsideLevels("Pages")])
        let gallery = PackageLayout.levels(of: "NamusKitUIGallery")
        #expect(gallery == ["Pages"])
        #expect(PackageLayout.problems(in: ["Pages/Shell/PageShell.swift"], allowing: [], levels: gallery) == [])
        #expect(PackageLayout.problems(in: [], allowing: [], levels: gallery) == [.missingLevel("Pages")])
        #expect(PackageLayout.levels(of: "NamusKitCore") == PackageLayout.levels)
    }

    @Test("Every level is there, and holds a placeholder only while it's empty")
    func levelsAndPlaceholders() {
        #expect(
            PackageLayout.problems(in: ["Atoms/Value.swift", "Molecules/.gitkeep"], allowing: [])
                == [.missingLevel("Organisms"), .missingLevel("Templates"), .missingLevel("Pages")]
        )
        #expect(PackageLayout.problems(in: tidy + ["Atoms/.gitkeep"], allowing: []) == [.leftoverPlaceholder("Atoms")])
        #expect(PackageLayout.problems(in: tidy + ["Atoms/Theme/.gitkeep"], allowing: []) == [])
    }
}

/// The layout docs/KITS.md sets for every kit's sources and tests: five level folders, and beside them only the DocC
/// catalogue and `Resources`.
enum PackageLayout {
    /// The levels, smallest first.
    static let levels = ["Atoms", "Molecules", "Organisms", "Templates", "Pages"]

    /// The kits that split the levels between them: NamusKitUI holds the four below Pages, and its gallery,
    /// NamusKitUIGallery, the Pages level, so an app that links the kit builds none of its samples.
    static let splitLevels: [String: [String]] = [
        "NamusKitUI": ["Atoms", "Molecules", "Organisms", "Templates"],
        "NamusKitUIGallery": ["Pages"]
    ]

    /// The levels `kit`'s sources and tests hold: all five, unless it splits them with another kit.
    static func levels(of kit: String) -> [String] {
        splitLevels[kit] ?? levels
    }

    /// The empty file that keeps an empty level in git, which keeps no empty folders.
    static let placeholder = ".gitkeep"

    /// Something in a kit's folder that breaks the layout.
    enum Problem: Hashable {
        /// A file sits at the folder's root, outside every level.
        case fileAtRoot(String)

        /// A folder sits beside the levels and is neither a level nor one the folder may hold.
        case folderOutsideLevels(String)

        /// A level is missing: no code, and no placeholder.
        case missingLevel(String)

        /// Swift code sits in the DocC catalogue or `Resources` instead of a level.
        case codeOutsideLevels(String)

        /// A level holds files and still its placeholder.
        case leftoverPlaceholder(String)
    }

    /// What breaks the layout in a kit's sources.
    static func sourceProblems(of kit: String, in root: URL) throws -> Set<Problem> {
        let folder = root.appending(path: "Sources").appending(path: kit)
        return problems(in: try files(in: folder), allowing: ["\(kit).docc", "Resources"], levels: levels(of: kit))
    }

    /// What breaks the layout in a kit's tests.
    static func testProblems(of kit: String, in root: URL) throws -> Set<Problem> {
        let folder = root.appending(path: "Tests").appending(path: "\(kit)Tests")
        return problems(in: try files(in: folder), allowing: ["Resources"], levels: levels(of: kit))
    }

    /// What breaks the layout in a folder holding `files`, given as paths relative to it, when it holds `levels`, all
    /// five unless its kit splits them, and may hold `extraFolders` beside them.
    static func problems(
        in files: [String],
        allowing extraFolders: Set<String>,
        levels: [String] = PackageLayout.levels
    ) -> Set<Problem> {
        var problems: Set<Problem> = []
        var kept: Set<String> = []
        var filled: Set<String> = []
        for path in files {
            let components = path.split(separator: "/").map(String.init)
            guard components.count > 1 else {
                problems.insert(.fileAtRoot(path))
                continue
            }
            let top = components[0]
            if levels.contains(top) {
                if components == [top, placeholder] {
                    kept.insert(top)
                } else {
                    filled.insert(top)
                }
            } else if extraFolders.contains(top) {
                if path.hasSuffix(".swift") {
                    problems.insert(.codeOutsideLevels(path))
                }
            } else {
                problems.insert(.folderOutsideLevels(top))
            }
        }
        for level in levels {
            switch (kept.contains(level), filled.contains(level)) {
            case (false, false): problems.insert(.missingLevel(level))
            case (true, true): problems.insert(.leftoverPlaceholder(level))
            default: break
            }
        }
        return problems
    }

    /// The paths of the files in `folder` and the folders below it, relative to it, leaving out hidden files other
    /// than placeholders, such as the ones Finder leaves.
    static func files(in folder: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false)).filter { path in
            let components = path.split(separator: "/")
            let hidden = components.dropLast().contains { $0.hasPrefix(".") }
                || components.last.map { $0.hasPrefix(".") && $0 != placeholder } ?? true
            let isFile = (try? folder.appending(path: path).resourceValues(forKeys: [.isRegularFileKey]))?
                .isRegularFile == true
            return isFile && hidden == false
        }
    }

    /// The names of what `folder` holds, files and folders, leaving out hidden ones.
    static func entries(in folder: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { $0.hasPrefix(".") == false })
    }

    /// The names of the folders `folder` holds, leaving out hidden ones.
    static func folders(in folder: URL) throws -> Set<String> {
        try entries(in: folder).filter { name in
            (try? folder.appending(path: name).resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        }
    }
}
