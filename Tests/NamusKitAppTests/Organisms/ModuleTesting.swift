import Foundation
import NamusKitCore
import NamusKitTesting
@testable import NamusKitApp

/// What the model's lifecycle tests share: a journal the modules write to, a clock moved by hand, and makers of
/// modules and models over them.
@MainActor
protocol ModuleTesting {
    var journal: Journal { get }
    var clock: ManualClock { get }
}

extension ModuleTesting {
    func module(
        _ id: ModuleID,
        needs dependencies: [ModuleDependency] = [],
        provides capabilities: [AnyCapability] = [],
        body: @escaping @Sendable (any ModuleContext) async throws -> Void = { _ in },
        stopBody: @escaping @Sendable () async -> Void = {}
    ) -> TestModule {
        TestModule(
            id: id,
            dependencies: dependencies,
            capabilities: capabilities,
            journal: journal,
            body: body,
            stopBody: stopBody
        )
    }

    func model(
        _ modules: [any Module],
        requiredModules: Set<ModuleID> = [],
        timeouts: ModuleTimeouts = ModuleTimeouts(),
        log: Log = .disabled
    ) -> AppModel {
        AppModel(modules: modules, requiredModules: requiredModules, timeouts: timeouts, clock: clock, log: log)
    }
}
