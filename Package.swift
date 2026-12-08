// swift-tools-version: 6.2
// NamusKit: a family of small, composable Swift kits for building apps. MIT licence.
// One package, one version for every kit. Each kit is its own product, so an app links only what it uses.
// The kit map, layers and rules are in docs/KITS.md. A lower kit never imports a higher one.
import PackageDescription

let package = Package(
    name: "NamusKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "NamusKitCore", targets: ["NamusKitCore"]),
        .library(name: "NamusKitWire", targets: ["NamusKitWire"]),
        .library(name: "NamusKitIdentity", targets: ["NamusKitIdentity"]),
        .library(name: "NamusKitAPI", targets: ["NamusKitAPI"]),
        .library(name: "NamusKitAI", targets: ["NamusKitAI"]),
        .library(name: "NamusKitUI", targets: ["NamusKitUI"]),
    ],
    targets: [
        // Base layer
        .target(name: "NamusKitCore"),
        .target(name: "NamusKitWire", dependencies: ["NamusKitCore"]),
        // Identity layer
        .target(name: "NamusKitIdentity", dependencies: ["NamusKitCore", "NamusKitWire"]),
        // Network layer
        .target(name: "NamusKitAPI", dependencies: ["NamusKitCore", "NamusKitWire"]),
        // Domain layer
        .target(name: "NamusKitAI", dependencies: ["NamusKitCore"]),
        // Design layer: depends on nothing but Apple's frameworks
        .target(name: "NamusKitUI", resources: [.process("Resources")]),

        .testTarget(name: "NamusKitCoreTests", dependencies: ["NamusKitCore"]),
        .testTarget(name: "NamusKitWireTests", dependencies: ["NamusKitWire"]),
        .testTarget(name: "NamusKitIdentityTests", dependencies: ["NamusKitIdentity"]),
        .testTarget(name: "NamusKitAPITests", dependencies: ["NamusKitAPI"]),
        .testTarget(name: "NamusKitAITests", dependencies: ["NamusKitAI"]),
        .testTarget(name: "NamusKitUITests", dependencies: ["NamusKitUI"]),
    ],
    swiftLanguageModes: [.v6]
)
