// swift-tools-version: 6.4
// NamusKit: a family of small, composable Swift kits for building apps. MIT licence.
// One package, one version for every kit. Each kit is its own product, so an app links only what it uses.
// The kit map, layers and rules are in docs/KITS.md. A lower kit never imports a higher one.
import PackageDescription

let package = Package(
    name: "NamusKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "NamusKitNostr", targets: ["NamusKitNostr"]),
        .library(name: "NamusKitCore", targets: ["NamusKitCore"]),
        .library(name: "NamusKitWire", targets: ["NamusKitWire"]),
        .library(name: "NamusKitIdentity", targets: ["NamusKitIdentity"]),
        .library(name: "NamusKitAPI", targets: ["NamusKitAPI"]),
        .library(name: "NamusKitRealtime", targets: ["NamusKitRealtime"]),
        .library(name: "NamusKitSync", targets: ["NamusKitSync"]),
        .library(name: "NamusKitAI", targets: ["NamusKitAI"]),
        .library(name: "NamusKitUI", targets: ["NamusKitUI"]),
        .library(name: "NamusKitTesting", targets: ["NamusKitTesting"]),
        .library(name: "NamusKitCoreTesting", targets: ["NamusKitCoreTesting"]),
        .library(name: "NamusKitMessaging", targets: ["NamusKitMessaging"]),
        .library(name: "NamusKitMesh", targets: ["NamusKitMesh"]),
        .library(name: "NamusKitMedia", targets: ["NamusKitMedia"]),
        .library(name: "NamusKitCalls", targets: ["NamusKitCalls"]),
        .library(name: "NamusKitPurchases", targets: ["NamusKitPurchases"]),
        .library(name: "NamusKitNotifications", targets: ["NamusKitNotifications"]),
        .library(name: "NamusKitContacts", targets: ["NamusKitContacts"]),
        .library(name: "NamusKitSearch", targets: ["NamusKitSearch"]),
        .library(name: "NamusKitGroups", targets: ["NamusKitGroups"]),
        .library(name: "NamusKitLanguage", targets: ["NamusKitLanguage"]),
        .library(name: "NamusKitSettingsUI", targets: ["NamusKitSettingsUI"]),
        .library(name: "NamusKitOnboardingUI", targets: ["NamusKitOnboardingUI"]),
        .library(name: "NamusKitPlacesUI", targets: ["NamusKitPlacesUI"]),
        .library(name: "NamusKitApp", targets: ["NamusKitApp"]),
        .library(name: "NamusKitRenderer", targets: ["NamusKitRenderer"]),
        .library(name: "NamusKitRendererTesting", targets: ["NamusKitRendererTesting"]),
        .library(name: "NamusKitTor", targets: ["NamusKitTor"]),
        .library(name: "NamusKitRTC", targets: ["NamusKitRTC"]),
        .library(name: "NamusKitCallsRTC", targets: ["NamusKitCallsRTC"]),
        .library(name: "NamusKitChatUI", targets: ["NamusKitChatUI"]),
        .library(name: "NamusKitChatsUI", targets: ["NamusKitChatsUI"]),
        .library(name: "NamusKitCallsUI", targets: ["NamusKitCallsUI"]),
        .library(name: "NamusKitContactsUI", targets: ["NamusKitContactsUI"]),
        .library(name: "NamusKitMediaUI", targets: ["NamusKitMediaUI"]),
        .library(name: "NamusKitPlaces", targets: ["NamusKitPlaces"]),
        .library(name: "NamusKitSafety", targets: ["NamusKitSafety"]),
    ],
    dependencies: [
        // secp256k1 (BIP-340 Schnorr signatures and ECDH) for the Nostr kit; MIT, wraps bitcoin-core libsecp256k1.
        .package(url: "https://github.com/21-DOT-DEV/swift-secp256k1", .upToNextMinor(from: "0.25.1")),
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
        // Design layer: depends only on Core, for its Log
        .target(name: "NamusKitUI", dependencies: ["NamusKitCore"], resources: [.process("Resources")]),

        // Wave 3
        // Test doubles, for test targets only. CoreTesting fills Core's seams with Core alone; Testing gives it too,
        // with the doubles that need the kits above (seed keys, a stub server).
        .target(name: "NamusKitCoreTesting", dependencies: ["NamusKitCore"]),
        .target(name: "NamusKitTesting", dependencies: ["NamusKitCore", "NamusKitCoreTesting", "NamusKitIdentity", "NamusKitAPI", "NamusKitNostr"]),
        .target(name: "NamusKitMessaging", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitIdentity", "NamusKitSync"]),
        .target(name: "NamusKitMesh", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitIdentity"]),
        .target(name: "NamusKitMedia", dependencies: ["NamusKitCore", "NamusKitWire"]),
        .target(name: "NamusKitCalls", dependencies: ["NamusKitCore", "NamusKitNotifications"]),
        .target(name: "NamusKitPurchases", dependencies: ["NamusKitCore"]),
        // Wave 4
        .target(name: "NamusKitPlaces", dependencies: ["NamusKitCore"]),
        .target(name: "NamusKitSafety", dependencies: ["NamusKitCore", "NamusKitPlaces", "NamusKitNotifications"]),
        // Wave 5: screen wiring, connecting data kits to NamusKitUI's views
        .target(name: "NamusKitChatUI", dependencies: ["NamusKitCore", "NamusKitIdentity", "NamusKitSync", "NamusKitUI", "NamusKitMessaging", "NamusKitMedia"]),
        .target(name: "NamusKitChatsUI", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitUI", "NamusKitMessaging", "NamusKitContacts", "NamusKitGroups", "NamusKitSearch"], resources: [.process("Resources")]),
        .target(name: "NamusKitCallsUI", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitUI", "NamusKitCalls", "NamusKitContacts"], resources: [.process("Resources")]),
        .target(name: "NamusKitContactsUI", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitUI", "NamusKitContacts", "NamusKitIdentity"], resources: [.process("Resources")]),
        .target(name: "NamusKitMediaUI", dependencies: ["NamusKitCore", "NamusKitUI", "NamusKitMedia"], resources: [.process("Resources")]),
        // Network: Tor and WebRTC seams (binaries are optional, separate products later)
        .target(name: "NamusKitTor", dependencies: ["NamusKitCore", "NamusKitAPI"]),
        .target(name: "NamusKitRTC", dependencies: ["NamusKitCore"]),
        // Domain: wiring of NamusKitCalls' media seam over NamusKitRTC's sessions
        .target(name: "NamusKitCallsRTC", dependencies: ["NamusKitCore", "NamusKitCalls", "NamusKitRTC"]),
        // Wave 6: screen wiring
        .target(name: "NamusKitSettingsUI", dependencies: ["NamusKitCore"], resources: [.process("Resources")]),
        .target(name: "NamusKitOnboardingUI", dependencies: ["NamusKitCore", "NamusKitUI", "NamusKitNotifications", "NamusKitPlaces"]),
        .target(name: "NamusKitPlacesUI", dependencies: ["NamusKitCore", "NamusKitUI", "NamusKitPlaces"], resources: [.process("Resources")]),
        // The Namus language: parser, validator, formulas (no SwiftUI)
        .target(name: "NamusKitLanguage", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitIdentity"]),
        .target(name: "NamusKitRenderer", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitLanguage", "NamusKitUI", "NamusKitApp", "NamusKitRealtime", "NamusKitAPI"], resources: [.process("Resources")]),
        // Beside the renderer, for tests and tools only: describes what it draws. No app links it.
        .target(name: "NamusKitRendererTesting", dependencies: ["NamusKitRenderer", "NamusKitLanguage", "NamusKitUI", "NamusKitCore"]),
        .target(name: "NamusKitApp", dependencies: ["NamusKitCore", "NamusKitUI"], resources: [.process("Resources")]),
        .target(name: "NamusKitNostr", dependencies: ["NamusKitCore", "NamusKitWire", "NamusKitRealtime", .product(name: "P256K", package: "swift-secp256k1")]),
        .testTarget(name: "NamusKitCoreTests", dependencies: ["NamusKitCore", "NamusKitCoreTesting"]),
        .testTarget(name: "NamusKitWireTests", dependencies: ["NamusKitWire"]),
        .testTarget(name: "NamusKitIdentityTests", dependencies: ["NamusKitIdentity", "NamusKitCore"]),
        .testTarget(name: "NamusKitAPITests", dependencies: ["NamusKitAPI", "NamusKitCore"]),
        .testTarget(name: "NamusKitRealtimeTests", dependencies: ["NamusKitRealtime", "NamusKitCore", "NamusKitAPI"]),
        .testTarget(name: "NamusKitSyncTests", dependencies: ["NamusKitSync", "NamusKitCore", "NamusKitWire"]),
        .testTarget(name: "NamusKitAITests", dependencies: ["NamusKitAI", "NamusKitCore"]),
        .testTarget(name: "NamusKitUITests", dependencies: ["NamusKitUI", "NamusKitCore", "NamusKitTesting"]),
        .testTarget(name: "NamusKitCoreTestingTests", dependencies: ["NamusKitCoreTesting", "NamusKitCore"]),
        .testTarget(
            name: "NamusKitTestingTests",
            dependencies: ["NamusKitTesting", "NamusKitCore", "NamusKitIdentity", "NamusKitAPI", "NamusKitNostr"]
        ),
        .testTarget(name: "NamusKitMessagingTests", dependencies: ["NamusKitMessaging", "NamusKitCore", "NamusKitWire", "NamusKitIdentity", "NamusKitSync"]),
        .testTarget(name: "NamusKitMeshTests", dependencies: ["NamusKitMesh", "NamusKitCore", "NamusKitIdentity", "NamusKitTesting"]),
        .testTarget(name: "NamusKitMediaTests", dependencies: ["NamusKitMedia", "NamusKitCore"]),
        .testTarget(name: "NamusKitCallsTests", dependencies: ["NamusKitCalls", "NamusKitCore", "NamusKitNotifications", "NamusKitTesting"]),
        .testTarget(name: "NamusKitPurchasesTests", dependencies: ["NamusKitPurchases", "NamusKitCore"]),
        .testTarget(name: "NamusKitNotificationsTests", dependencies: ["NamusKitNotifications", "NamusKitCore", "NamusKitCoreTesting"]),
        .testTarget(name: "NamusKitContactsTests", dependencies: ["NamusKitContacts", "NamusKitCore", "NamusKitIdentity", "NamusKitWire"]),
        .testTarget(name: "NamusKitSearchTests", dependencies: ["NamusKitSearch", "NamusKitCore"]),
        .testTarget(name: "NamusKitGroupsTests", dependencies: ["NamusKitGroups", "NamusKitCore", "NamusKitIdentity", "NamusKitWire", "NamusKitTesting"]),
        .testTarget(name: "NamusKitChatUITests", dependencies: ["NamusKitChatUI", "NamusKitCore", "NamusKitIdentity", "NamusKitSync", "NamusKitUI", "NamusKitMessaging", "NamusKitMedia", "NamusKitTesting"]),
        .testTarget(name: "NamusKitChatsUITests", dependencies: ["NamusKitChatsUI", "NamusKitCore", "NamusKitIdentity", "NamusKitUI", "NamusKitMessaging", "NamusKitContacts", "NamusKitGroups", "NamusKitSearch", "NamusKitSync", "NamusKitTesting"]),
        .testTarget(name: "NamusKitCallsUITests", dependencies: ["NamusKitCallsUI", "NamusKitCore", "NamusKitWire", "NamusKitUI", "NamusKitCalls", "NamusKitContacts", "NamusKitIdentity", "NamusKitTesting"]),
        .testTarget(name: "NamusKitContactsUITests", dependencies: ["NamusKitContactsUI", "NamusKitCore", "NamusKitWire", "NamusKitUI", "NamusKitContacts", "NamusKitIdentity", "NamusKitTesting"]),
        .testTarget(name: "NamusKitMediaUITests", dependencies: ["NamusKitMediaUI", "NamusKitCore", "NamusKitUI", "NamusKitMedia", "NamusKitTesting"]),
        .testTarget(name: "NamusKitPlacesTests", dependencies: ["NamusKitPlaces", "NamusKitCore", "NamusKitTesting"]),
        .testTarget(name: "NamusKitSafetyTests", dependencies: ["NamusKitSafety", "NamusKitPlaces", "NamusKitNotifications", "NamusKitCore", "NamusKitTesting"]),
        .testTarget(name: "NamusKitTorTests", dependencies: ["NamusKitTor", "NamusKitCore", "NamusKitAPI", "NamusKitTesting"]),
        .testTarget(name: "NamusKitRTCTests", dependencies: ["NamusKitRTC", "NamusKitCore", "NamusKitTesting"]),
        .testTarget(name: "NamusKitCallsRTCTests", dependencies: ["NamusKitCallsRTC", "NamusKitRTC", "NamusKitCalls", "NamusKitCore", "NamusKitTesting"]),
        .testTarget(name: "NamusKitSettingsUITests", dependencies: ["NamusKitSettingsUI", "NamusKitCore"]),
        .testTarget(name: "NamusKitOnboardingUITests", dependencies: ["NamusKitOnboardingUI", "NamusKitCore", "NamusKitUI", "NamusKitNotifications", "NamusKitPlaces"]),
        .testTarget(name: "NamusKitPlacesUITests", dependencies: ["NamusKitPlacesUI", "NamusKitCore", "NamusKitUI", "NamusKitPlaces", "NamusKitTesting"]),
        .testTarget(name: "NamusKitLanguageTests", dependencies: ["NamusKitLanguage", "NamusKitCore", "NamusKitWire", "NamusKitIdentity", "NamusKitTesting", "NamusKitUI", "NamusKitOnboardingUI"]),
        .testTarget(name: "NamusKitRendererTests", dependencies: ["NamusKitRenderer", "NamusKitLanguage", "NamusKitUI", "NamusKitApp", "NamusKitCore", "NamusKitWire", "NamusKitIdentity", "NamusKitRealtime", "NamusKitAPI", "NamusKitTesting", "NamusKitRendererTesting"], resources: [.process("Resources")]),
        .testTarget(
            name: "NamusKitRendererTestingTests",
            dependencies: [
                "NamusKitRendererTesting", "NamusKitRenderer", "NamusKitLanguage", "NamusKitUI", "NamusKitTesting"
            ],
            exclude: ["Organisms/Goldens", "Organisms/WorkBaseline.json"]
        ),
        .testTarget(name: "NamusKitAppTests", dependencies: ["NamusKitApp", "NamusKitCore", "NamusKitUI", "NamusKitTesting"]),
        .testTarget(name: "NamusKitNostrTests", dependencies: ["NamusKitNostr", "NamusKitRealtime", "NamusKitWire", "NamusKitCore", "NamusKitTesting"]),
    ],
    swiftLanguageModes: [.v6]
)
