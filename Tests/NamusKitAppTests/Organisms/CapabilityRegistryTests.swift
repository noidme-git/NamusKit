import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// The capability registry keeps what starting and started modules provide, and a module's context lets it read and
/// provide only what it declared. The context is an organism, so the tests sit with the organisms.
struct CapabilityRegistryTests {
    let sink = InMemoryLogSink()

    var registry: CapabilityRegistry {
        CapabilityRegistry(log: testLog(sink))
    }

    func context(
        _ module: ModuleID,
        in registry: CapabilityRegistry,
        needs: [AnyCapability] = [],
        provides: [AnyCapability] = []
    ) -> StartContext {
        StartContext(
            module: module,
            log: .disabled,
            stopwatch: Stopwatch(ManualClock()),
            registry: Registry(),
            sceneActivity: .active,
            dependencies: Set(needs),
            provisions: Set(provides),
            capabilities: registry
        )
    }

    @Test("Values are kept in the order they were provided; providing again replaces a module's own value")
    func order() throws {
        let registry = registry
        registry.open(for: "a")
        registry.open(for: "b")
        try registry.provide(1, for: .numbers, by: "a")
        try registry.provide(2, for: .numbers, by: "b")
        try registry.provide(3, for: .numbers, by: "a")
        #expect(registry.values(for: Capability<Int>.numbers) == [3, 2])
        #expect(registry.hasProvision(of: "numbers", by: "a"))
        #expect(registry.hasProvision(of: "number", by: "a") == false)
    }

    @Test("Closing a module withdraws its values and refuses what it provides later")
    func close() throws {
        let registry = registry
        registry.open(for: "a")
        try registry.provide(1, for: .number, by: "a")
        registry.close(for: "a")
        #expect(registry.values(for: Capability<Int>.number) == [])
        #expect(throws: AppError.capabilityUnavailable("number")) { try registry.provide(2, for: .number, by: "a") }
        #expect(throws: AppError.capabilityUnavailable("number")) { try registry.provide(2, for: .number, by: "never") }
    }

    @Test("A context reads and provides what its module declared")
    func declared() throws {
        let registry = registry
        registry.open(for: "payments")
        registry.open(for: "checkout")
        let payments = context("payments", in: registry, provides: [AnyCapability(Capability<Int>.number)])
        try payments.provide(7, for: .number)
        let checkout = context("checkout", in: registry, needs: [AnyCapability(Capability<Int>.number)])
        #expect(try checkout.value(for: Capability<Int>.number) == 7)
        #expect(try checkout.values(for: Capability<Int>.number) == [7])
        #expect(try payments.value(for: Capability<Int>.number) == 7, "a provider may read its own")
    }

    @Test("A context refuses what its module didn't declare, or declared under another type")
    func undeclared() {
        let registry = registry
        registry.open(for: "a")
        let context = context("a", in: registry, needs: [AnyCapability(Capability<Int>.number)])
        #expect(throws: AppError.undeclaredDependency(capability: "numbers", module: "a")) {
            try context.values(for: Capability<Int>.numbers)
        }
        #expect(throws: AppError.undeclaredDependency(capability: "number", module: "a")) {
            try context.value(for: Capability<String>.numberAsText)
        }
        #expect(throws: AppError.undeclaredCapability(capability: "number", module: "a")) {
            try context.provide(1, for: .number)
        }
    }

    @Test("Reading a declared capability no started module provides is unavailable; reading them all is empty")
    func unavailable() throws {
        let context = context("a", in: registry, needs: [AnyCapability(Capability<Int>.number)])
        #expect(throws: AppError.capabilityUnavailable("number")) { try context.value(for: Capability<Int>.number) }
        #expect(try context.values(for: Capability<Int>.number) == [])
    }

    @Test("The registry logs provisions and withdrawals at debug, refusals at warning")
    func log() throws {
        let registry = registry
        registry.open(for: "a")
        try registry.provide(1, for: .number, by: "a")
        registry.close(for: "a")
        _ = try? registry.provide(1, for: .number, by: "a")
        let reader = context("b", in: registry, needs: [AnyCapability(Capability<Int>.number)])
        _ = try? reader.value(for: Capability<Int>.number)
        _ = try? reader.values(for: Capability<Int>.numbers)
        _ = try? reader.provide(1, for: .number)
        let entries = sink.entries
        #expect(entries.allSatisfy { $0.category == "app.capabilities" })
        #expect(entries.map(\.level) == [.debug, .debug, .warning, .debug, .warning, .warning, .warning])
        #expect(entries.map(\.message) == [
            "a provided number",
            "withdrew 1 capabilities of a",
            "refused number from a, which isn't starting or started",
            "b read number from 0 providers",
            "b found no started provider of number",
            "b read numbers without declaring it",
            "b provided number without declaring it"
        ])
    }
}
