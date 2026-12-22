import Foundation
import Testing

/// The README's Requirements say what Package.swift asks for, checked on every test run: the Swift of its tools version
/// and the oldest system of each platform it names. The manifest owns both, and the README repeats them for people, so
/// a change to one that leaves the other behind fails here. It reads the package's own files, so it sits with the
/// highest level.
struct RequirementsTests {
    // MARK: The package

    @Test(
        "The README's Requirements are the manifest's",
        .enabled(if: RequirementsTests.hasReadme, "a copy of the package without its README")
    )
    func theReadmeAsksForWhatTheManifestDoes() throws {
        let root = PackageLayoutTests.root
        let manifest = try String(contentsOf: root.appending(path: "Package.swift"), encoding: .utf8)
        let readme = try String(contentsOf: root.appending(path: "README.md"), encoding: .utf8)
        #expect(PackageRequirements(readme: readme) == PackageRequirements(manifest: manifest))
    }

    // MARK: The check

    @Test("A manifest asks for the Swift of its tools version and each platform's oldest system")
    func readingAManifest() {
        let manifest = """
            // swift-tools-version: 6.4
            import PackageDescription

            let package = Package(
                name: "Kits",
                platforms: [.iOS(.v26), .macOS(.v26)],
                targets: [.target(name: "Kit", swiftSettings: [.define("MAC", .when(platforms: [.macOS]))])]
            )
            """
        let expected = PackageRequirements(swift: "6.4", systems: ["iOS 26", "macOS 26"])
        #expect(PackageRequirements(manifest: manifest) == expected)
    }

    @Test("A README asks for what its Requirements section lists, and nothing said elsewhere")
    func readingAReadme() {
        let readme = """
            # Kits

            Built since Swift 5.9, for macOS 14 or later.

            ## Requirements

            - iOS 26 or later, macOS 26 or later
            - Swift 6.4 (Xcode 27)

            ## Installation

            - Swift 6.2 or later
            """
        let expected = PackageRequirements(swift: "6.4", systems: ["iOS 26", "macOS 26"])
        #expect(PackageRequirements(readme: readme) == expected)
    }

    // MARK: Reading the package

    /// Whether the package holds its README, which a copy of it with only some kits may leave out.
    static var hasReadme: Bool {
        let readme = PackageLayoutTests.root.appending(path: "README.md")
        return FileManager.default.fileExists(atPath: readme.path(percentEncoded: false))
    }
}

/// What a package asks for to build: a Swift version and the oldest system of each platform.
struct PackageRequirements: Equatable {
    /// The Swift version, such as "6.4", or nil when none is named.
    var swift: String?
    /// The oldest system of each platform, such as "iOS 26", in the order they're named.
    var systems: [String]

    init(swift: String?, systems: [String]) {
        self.swift = swift
        self.systems = systems
    }

    /// What `manifest`, a Package.swift, asks for: the Swift of its tools version, and the systems its platforms name.
    init(manifest: String) {
        swift = manifest.firstMatch(of: #/swift-tools-version:\s*(?<version>\d+\.\d+)/#)
            .map { String($0.output.version) }
        systems = manifest.matches(of: #/\.(?<platform>\w+OS)\(\.v(?<version>\d+)\)/#)
            .map { "\($0.output.platform) \($0.output.version)" }
    }

    /// What `readme` asks for in its Requirements section: a line naming Swift, and each system "or later".
    init(readme: String) {
        let section = readme.split(separator: "\n", omittingEmptySubsequences: false)
            .drop { $0 != "## Requirements" }.dropFirst()
            .prefix { !$0.hasPrefix("## ") }
            .joined(separator: "\n")
        swift = section.firstMatch(of: #/^- Swift (?<version>\d+\.\d+)/#.anchorsMatchLineEndings())
            .map { String($0.output.version) }
        systems = section.matches(of: #/\b(?<platform>\w+OS) (?<version>\d+) or later/#)
            .map { "\($0.output.platform) \($0.output.version)" }
    }
}
