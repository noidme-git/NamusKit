// swift-tools-version: 6.2
// The namus tool: the Namus language's compiler front end and its command. MIT licence.
// A package of its own that no app links: apps link the kits in the root package, never this one.
// NamusSyntax reads source files (source text, the lexer, the parser, diagnostics); NamusCheck checks a project's
// static semantics, with the root package's NamusKitLanguage for the rules the 0.1 format owns; the `namus`
// executable runs them.
import PackageDescription

let package = Package(
    name: "namus",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .executable(name: "namus", targets: ["namus"])
    ],
    dependencies: [
        .package(name: "NamusKit", path: "../..")
    ],
    targets: [
        .target(name: "NamusSyntax"),
        .target(name: "NamusCheck", dependencies: [
            "NamusSyntax", .product(name: "NamusKitLanguage", package: "NamusKit")
        ]),
        // NamusFormat prints a source file in the canonical format (spec chapter 6): `namus fmt`.
        .target(name: "NamusFormat", dependencies: ["NamusSyntax"]),
        .executableTarget(name: "namus", dependencies: ["NamusSyntax", "NamusCheck", "NamusFormat"]),
        // What the test targets share: seeded random numbers, the shrinker and the property check.
        .target(name: "NamusTestSupport", path: "Tests/NamusTestSupport"),
        .testTarget(name: "NamusSyntaxTests", dependencies: ["NamusSyntax", "namus", "NamusTestSupport"]),
        .testTarget(name: "NamusCheckTests", dependencies: ["NamusCheck", "NamusSyntax", "NamusTestSupport"]),
        .testTarget(name: "NamusFormatTests", dependencies: ["NamusFormat", "NamusSyntax", "NamusTestSupport"])
    ],
    swiftLanguageModes: [.v6]
)
