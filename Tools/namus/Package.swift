// swift-tools-version: 6.2
// The namus tool: the Namus language's compiler front end and its command. MIT licence.
// A package of its own that no app links: apps link the kits in the root package, never this one.
// NamusSyntax reads source files (source text, the lexer, the parser, diagnostics); the `namus` executable runs it.
import PackageDescription

let package = Package(
    name: "namus",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .executable(name: "namus", targets: ["namus"])
    ],
    targets: [
        .target(name: "NamusSyntax"),
        .executableTarget(name: "namus", dependencies: ["NamusSyntax"]),
        .testTarget(name: "NamusSyntaxTests", dependencies: ["NamusSyntax", "namus"])
    ],
    swiftLanguageModes: [.v6]
)
