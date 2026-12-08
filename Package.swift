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
        .library(name: "NamusKitRealtime", targets: ["NamusKitRealtime"]),
        .library(name: "NamusKitSync", targets: ["NamusKitSync"]),
        .library(name: "NamusKitAI", targets: ["NamusKitAI"]),
        .library(name: "NamusKitUI", targets: ["NamusKitUI"]),
        .library(name: "NamusKitNotifications", targets: ["NamusKitNotifications"]),
        .library(name: "NamusKitContacts", targets: ["NamusKitContacts"]),
        .library(name: "NamusKitSearch", targets: ["NamusKitSearch"]),
        .library(name: "NamusKitGroups", targets: ["NamusKitGroups"]),
    ],
    targets: [
        // Base layer
        .target(name: "NamusKitCore"),
        .target(name: "NamusKitWire"),
        // Identity layer
        .target(name: "NamusKitIdentity", dependencies: ["NamusKitCore", "NamusKitWire"]),
        // Network layer
        .target(name: "NamusKitAPI", dependencies: ["NamusKitCore"]),
        .target(name: "NamusKitRealtime", dependencies: ["NamusKitCore", "NamusKitAPI"]),
        .target(name: "NamusKitSync", dependencies: ["NamusKitCore", "NamusKitWire"]),
        // Domain layer
        .target(name: "NamusKitAI", dependencies: ["NamusKitCore"]),
        .target(name: "NamusKitNotifications", dependencies: ["NamusKitCore", "NamusKitWire"]),
        .target(name: "NamusKitContacts", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitIdentity"]),
        .target(name: "NamusKitSearch", dependencies: ["NamusKitCore"]),
        .target(name: "NamusKitGroups", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitIdentity"]),
        // Design layer: depends on nothing but Apple's frameworks
        .target(name: "NamusKitUI", resources: [.process("Resources")]),

        .testTarget(name: "NamusKitCoreTests", dependencies: ["NamusKitCore"]),
        .testTarget(name: "NamusKitWireTests", dependencies: ["NamusKitWire"]),
        .testTarget(name: "NamusKitIdentityTests", dependencies: ["NamusKitIdentity", "NamusKitCore"]),
        .testTarget(name: "NamusKitAPITests", dependencies: ["NamusKitAPI"]),
        .testTarget(name: "NamusKitRealtimeTests", dependencies: ["NamusKitRealtime"]),
        .testTarget(name: "NamusKitSyncTests", dependencies: ["NamusKitSync"]),
        .testTarget(name: "NamusKitAITests", dependencies: ["NamusKitAI", "NamusKitCore"]),
        .testTarget(name: "NamusKitUITests", dependencies: ["NamusKitUI"]),
        .testTarget(name: "NamusKitNotificationsTests", dependencies: ["NamusKitNotifications"]),
        .testTarget(name: "NamusKitContactsTests", dependencies: ["NamusKitContacts", "NamusKitCore", "NamusKitIdentity", "NamusKitWire"]),
        .testTarget(name: "NamusKitSearchTests", dependencies: ["NamusKitSearch"]),
        .testTarget(name: "NamusKitGroupsTests", dependencies: ["NamusKitGroups", "NamusKitCore", "NamusKitIdentity", "NamusKitWire"]),
    ],
    swiftLanguageModes: [.v6]
)
