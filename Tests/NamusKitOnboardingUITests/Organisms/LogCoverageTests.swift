import Foundation
import NamusKitCore
import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

/// Every operation of this kit that reads or saves the progress, moves through the flow, asks for a permission,
/// decides or fails writes to the log it's given: at the level docs/KITS.md sets, under "onboarding-ui", and never
/// with the identifier of the app's own step in the clear.
///
/// The tests name the app's own step "zebra-step" and check that no entry holds "zebra". They drive the model over an
/// in-memory store and scripted permissions, so they sit with the organisms.
@MainActor
@Suite("Log coverage", .timeLimit(.minutes(1)))
struct LogCoverageTests {
    let world = World()

    static let category = "onboarding-ui"

    /// The types that don't log, each with the reason.
    static let silentTypes: [String: String] = [
        "Permission": "A value.",
        "PermissionState": "A value: what a screen offers is worked out, not done.",
        "PermissionSource": "A seam: the sources that do I/O log, or leave it to the service they ask through.",
        "OnboardingStep": "A value.",
        "OnboardingProgress": "A value; the model logs reading and saving it.",
        "OnboardingError": "A value; the model logs the failure it stands for.",
        "OnboardingPolicy": "Pure rules; the model logs each move they decide, and each step passed over.",
        "NotificationPermissionSource":
            "Asks through NamusKitNotifications' Notifier, which logs the ask and the answer under \"notifications\".",
        "LocationPermissionSource":
            "Asks through NamusKitPlaces' Locator, which logs the ask and the answer under \"places\".",
        "ScriptedPermissionSource": "A stand-in for tests and previews: fakes don't log."
    ]

    /// The organism files that don't log, each with the reason.
    static let silentOrganisms: [String: String] = [
        "NotificationPermissionSource.swift": silentTypes["NotificationPermissionSource"]!,
        "LocationPermissionSource.swift": silentTypes["LocationPermissionSource"]!,
        "ScriptedPermissionSource.swift": silentTypes["ScriptedPermissionSource"]!,
        "LogMessage+Onboarding.swift": "How the kit's values read in a message; it writes nothing itself."
    ]

    /// The one logging type the tests can't drive: it shows the system's prompt.
    static let undriven: [String: String] = [
        "SystemContactsPermissionSource":
            "Asks the system's Contacts framework, whose prompt a test can't answer; its source's category is checked."
    ]

    // MARK: Helpers

    func expectEntry(
        _ level: LogLevel,
        _ fragment: String,
        category: String = LogCoverageTests.category,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = world.sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        for entry in world.sink.entries {
            #expect(
                !entry.message.localizedCaseInsensitiveContains("zebra"),
                "\(entry.category): \(entry.message)",
                sourceLocation: sourceLocation
            )
            #expect(entry.category == Self.category, "\(entry.category)", sourceLocation: sourceLocation)
        }
    }

    // MARK: Driving the model

    @Test("Starting, showing, continuing, skipping and finishing")
    func flow() async {
        let policy = OnboardingPolicy(
            steps: [.welcome, .custom("zebra-step"), .permission(.notifications), .finish],
            optionalSteps: [.custom("zebra-step")]
        )
        let model = world.model(policy)
        expectEntry(.debug, "No progress saved")
        await model.start()
        expectEntry(.debug, "Read permission notifications as notDetermined")
        expectEntry(.notice, "Starting onboarding with 4 steps")
        expectEntry(.notice, "Showing step welcome")
        model.skip()
        expectEntry(.warning, "Can't skip step welcome: it's required")
        model.advance()
        expectEntry(.info, "Continued from step welcome")
        expectEntry(.debug, "Saved the progress: 1 completed, 0 skipped")
        expectEntry(.notice, "Showing step custom <id:")
        model.goBack()
        expectEntry(.notice, "Went back to step welcome")
        model.advance()
        model.skip()
        expectEntry(.info, "Skipped step custom <id:")
        model.skip()
        expectEntry(.info, "Skipped step permission.notifications")
        model.advance()
        expectEntry(.notice, "Finished onboarding: 2 steps completed, 2 skipped")
        model.goBack()
        expectEntry(.warning, "Can't go back")
        model.advance()
        expectEntry(.warning, "Can't continue: no step is showing")
        model.reset()
        expectEntry(.notice, "Reset onboarding")
        expectNothingPersonal()
    }

    @Test("Resuming, skipping ahead and passing over")
    func resumingAndSkippingAhead() async throws {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        world.store.save(try JSONEncoder().encode(progress), to: World.key)
        world.contacts.setStatus(.denied)
        let model = world.model()
        expectEntry(.debug, "Read the progress: finished false, 1 completed")
        await model.start()
        expectEntry(.notice, "Resuming onboarding after 1 steps")
        model.skipAhead()
        expectEntry(.info, "Skipped 3 steps ahead from step profile")
        expectEntry(.debug, "Passing over step permission.contacts: its permission is denied")
        model.skipAhead()
        expectEntry(.warning, "Can't skip ahead from step finish: it's required")
        expectNothingPersonal()
    }

    @Test("Asking, answers, refusals and failures")
    func permissions() async {
        let policy = OnboardingPolicy(
            steps: [.permission(.notifications), .permission(.location), .finish],
            afterRefusal: .showSettings
        )
        world.notifications.answer = .denied
        let model = world.model(policy)
        await model.start()
        await model.requestPermission()
        expectEntry(.info, "Asking for permission notifications")
        expectEntry(.notice, "Permission notifications changed from notDetermined to denied")
        expectEntry(.notice, "Permission notifications after asking: denied")
        expectEntry(.notice, "Showing the way to Settings for permission notifications")
        await model.requestPermission()
        expectEntry(.warning, "Not asking for permission notifications: it's denied")
        world.notifications.setStatus(.authorized)
        await model.refreshPermissions()
        expectEntry(.info, "Permission notifications is allowed now: going on from its step")

        world.location.failure = PromptUnavailable()
        await model.requestPermission()
        expectEntry(.error, "Couldn't ask for permission location: PromptUnavailable")
        world.location.failure = nil
        world.location.answer = .notDetermined
        await model.requestPermission()
        expectEntry(.notice, "Permission location is still undecided: staying on its step")
        model.skip()
        model.advance()
        await model.requestPermission()
        expectEntry(.warning, "Can't ask for a permission: the step showing asks for none")
        expectNothingPersonal()
    }

    @Test("A refusal that moves on, and an answer after the person moved on")
    func movingOn() async {
        world.notifications.answer = .denied
        let model = world.model(OnboardingPolicy(steps: [.permission(.notifications), .finish]))
        await model.start()
        await model.requestPermission()
        expectEntry(.debug, "Moving on after the refusal")

        let gated = GatedPermissionSource(.location)
        let other = OnboardingModel(
            policy: OnboardingPolicy(steps: [.welcome, .permission(.location)]),
            permissions: [gated],
            store: InMemoryKeyValueStore(),
            log: world.log
        )
        await other.start()
        other.advance()
        let request = Task { await other.requestPermission() }
        await gated.waitUntilAsked()
        await other.requestPermission()
        expectEntry(.debug, "Already asking for permission location")
        other.advance()
        expectEntry(.warning, "Can't continue while the system's prompt is showing")
        other.skip()
        expectEntry(.warning, "Can't skip while the system's prompt is showing")
        other.skipAhead()
        expectEntry(.warning, "Can't skip ahead while the system's prompt is showing")
        other.goBack()
        expectEntry(.warning, "Can't go back while the system's prompt is showing")
        other.reset()
        gated.answer(.authorized)
        await request.value
        expectEntry(.debug, "The step changed while asking")
        expectNothingPersonal()
    }

    @Test("Starting twice at once, a read that comes too late, and an allowed step gone back to")
    func concurrentReads() async {
        let gated = GatedPermissionSource(.notifications)
        let model = OnboardingModel(
            policy: OnboardingPolicy(steps: [.welcome, .permission(.notifications), .finish]),
            permissions: [gated],
            store: world.store,
            log: world.log
        )
        gated.holdReads()
        let start = Task { await model.start() }
        await gated.waitUntilReading()
        await model.start()
        expectEntry(.debug, "Already starting")
        gated.releaseReads()
        await start.value
        model.advance()

        let request = Task { await model.requestPermission() }
        await gated.waitUntilAsked()
        gated.holdReads()
        let refresh = Task { await model.refreshPermissions() }
        await gated.waitUntilReading()
        gated.answer(.authorized)
        await request.value
        gated.releaseReads()
        await refresh.value
        expectEntry(.debug, "Dropping a read of permission notifications that began before a newer status")

        model.goBack()
        await model.refreshPermissions()
        expectEntry(.debug, "Permission notifications was allowed already: staying on its step")
        expectNothingPersonal()
    }

    @Test("Progress that can't be read, a finished flow, and nothing left to show")
    func storage() async throws {
        world.store.save(Data("zebra".utf8), to: World.key)
        let model = world.model(OnboardingPolicy(steps: [.permission(.notifications)]))
        expectEntry(.warning, "Couldn't read the saved progress, so onboarding begins at the start")
        world.notifications.setStatus(.denied)
        await model.start()
        expectEntry(.notice, "No step left to show")
        await model.start()
        expectEntry(.debug, "Onboarding is finished: nothing to show")
        expectNothingPersonal()
    }

}

extension LogCoverageTests {
    // MARK: What logs, and what doesn't

    @Test("Every source file that sets a category sets the kit's")
    func categories() throws {
        for file in try Self.sourceFiles() {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in source.matches(of: /\.category = "([^"]+)"/) {
                let isTheKits = match.1.wholeMatch(of: /onboarding-ui(\.[a-z]+(-[a-z]+)*)?/) != nil
                #expect(isTheKits, "\(file.lastPathComponent)")
            }
        }
        let contacts = try Self.source(of: "SystemContactsPermissionSource.swift")
        #expect(contacts.contains(#".category = "onboarding-ui.contacts""#))
        let model = try Self.source(of: "OnboardingModel.swift")
        #expect(model.contains(#".category = "onboarding-ui""#))
    }

    @Test("Atoms and molecules are value code, which doesn't log")
    func valueCodeDoesntLog() throws {
        for file in try Self.sourceFiles(level: "Atoms") + Self.sourceFiles(level: "Molecules") {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(!source.contains(/\blog\.(debug|info|notice|warning|error|write)\(/), "\(file.lastPathComponent)")
        }
    }

    @Test("Every organism logs, or is listed with the reason it doesn't")
    func everyOrganismIsAccountedFor() throws {
        for file in try Self.sourceFiles(level: "Organisms") {
            let source = try String(contentsOf: file, encoding: .utf8)
            let logs = source.contains(/\blog\.(debug|info|notice|warning|error|write)\(/)
            #expect(logs != (Self.silentOrganisms[file.lastPathComponent] != nil), "\(file.lastPathComponent)")
        }
    }

    @Test("Every public type logs, or is listed with the reason it doesn't")
    func everyPublicTypeIsAccountedFor() throws {
        var declared: Set<String> = []
        for file in try Self.sourceFiles() {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in source.matches(of: /(?m)^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/) {
                declared.insert(String(match.1))
            }
        }
        let logging: Set = ["OnboardingModel"]
        #expect(declared == logging.union(Self.silentTypes.keys).union(Self.undriven.keys))
    }

    // MARK: Sources

    static var kitFolder: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appending(path: "Sources/NamusKitOnboardingUI")
    }

    static func sourceFiles(level: String? = nil) throws -> [URL] {
        let levels = level.map { [$0] } ?? ["Atoms", "Molecules", "Organisms", "Templates", "Pages"]
        return try levels.flatMap { level in
            try FileManager.default.contentsOfDirectory(
                at: kitFolder.appending(path: level),
                includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "swift" }
        }
    }

    static func source(of fileName: String) throws -> String {
        let file = try #require(try sourceFiles().first { $0.lastPathComponent == fileName })
        return try String(contentsOf: file, encoding: .utf8)
    }
}
