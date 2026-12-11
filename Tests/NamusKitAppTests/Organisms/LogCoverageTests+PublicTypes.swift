import Foundation
import Testing
@testable import NamusKitApp

/// Every public type of the kit is accounted for: it writes to the log, or it's listed with why it doesn't.
extension LogCoverageTests {
    /// The kit's public types that write to the log, and the categories they write under.
    static let logging: [String: String] = [
        "AppModel": "app.lifecycle, app.scenes, app.routes, and app.graph and app.capabilities through its parts",
        "RouteTable": "app.routes",
        "AppRoot": "app.root"
    ]

    /// The kit's public types that write nothing, and why.
    static let silent: [String: String] = [
        "ModuleID": "a value", "SceneRole": "a value", "SceneActivity": "a value", "LinkSource": "a value",
        "LinkOrigins": "a value",
        "Capability": "a value a module declares", "AnyCapability": "a value a module declares",
        "ModuleDependency": "a value a module declares",
        "Module": "a protocol; the app model logs each call to a module",
        "ModuleContext": "a protocol; its implementation logs under app.capabilities",
        "ModuleStatus": "a value the model reports", "ModuleFailure": "a value the model reports",
        "LifecyclePhase": "a value the model reports", "StartupProgress": "a value the model reports",
        "ModuleTimeouts": "a value the model reads", "LinkOutcome": "a value the model returns",
        "Route": "a value; the table and the model log matches", "RouteValue": "a value of a route",
        "RoutePattern": "a value; the table logs each one added", "RouteParameter": "a rule; the table logs refusals",
        "RouteHandler": "a value; the model logs each route it opens",
        "AppError": "an error; whoever throws or catches it logs it"
    ]

    @Test("Every public type of the kit either logs or is listed as silent, with why")
    func silentTypes() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitApp")
        let logging = Set(Self.logging.keys)
        let silent = Set(Self.silent.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent), "unlisted: \(declared.subtracting(logging.union(silent)).sorted())")
        for (type, reason) in Self.silent {
            #expect(!reason.isEmpty, "\(type) has no reason")
        }
    }
}
