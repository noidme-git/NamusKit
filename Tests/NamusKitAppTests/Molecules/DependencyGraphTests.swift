import NamusKitCore
import Testing
@testable import NamusKitApp

/// The graph orders modules after what they need, the same way every time, and refuses the mistakes that make an
/// order impossible, naming the modules involved.
struct DependencyGraphTests {
    let journal = Journal()

    func module(
        _ id: ModuleID,
        needs dependencies: [Dependency] = [],
        provides capabilities: [AnyCapability] = []
    ) -> TestModule {
        TestModule(id: id, dependencies: dependencies, capabilities: capabilities, journal: journal)
    }

    func order(_ modules: [any Module]) throws -> [ModuleID] {
        try DependencyGraph(modules).order
    }

    // MARK: Order

    @Test("A module comes after the modules it needs, whatever order they're listed in")
    func chain() throws {
        let modules = [module("c", needs: [.module("b")]), module("b", needs: [.module("a")]), module("a")]
        #expect(try order(modules) == ["a", "b", "c"])
    }

    @Test("Where dependencies leave a choice, the app's order decides")
    func tieBreak() throws {
        #expect(try order([module("x"), module("y"), module("z")]) == ["x", "y", "z"])
        let diamond = [
            module("top", needs: [.module("left"), .module("right")]),
            module("right", needs: [.module("base")]),
            module("left", needs: [.module("base")]),
            module("base")
        ]
        #expect(try order(diamond) == ["base", "right", "left", "top"])
    }

    @Test("A capability's providers come before the modules that need it, all of them for one with many")
    func capabilities() throws {
        let modules = [
            module("checkout", needs: [.capability(Capability<Int>.number)]),
            module("settings", needs: [.capability(Capability<Int>.numbers)]),
            module("payments", provides: [AnyCapability(Capability<Int>.number)]),
            module("one", provides: [AnyCapability(Capability<Int>.numbers)]),
            module("two", provides: [AnyCapability(Capability<Int>.numbers)])
        ]
        let order = try order(modules)
        #expect(order == ["payments", "checkout", "one", "two", "settings"])
    }

    @Test("A missing optional dependency is left out; a present one still orders the start-up")
    func optional() throws {
        let optional = [Dependency.module("ghost").optional, .capability(Capability<Int>.number).optional]
        #expect(try order([module("a", needs: optional)])
            == ["a"])
        #expect(try order([module("a", needs: [.module("b").optional]), module("b")]) == ["b", "a"])
    }

    @Test("A module that needs a capability only it provides needs nothing else")
    func selfProvided() throws {
        let graph = try DependencyGraph([
            module(
                "a",
                needs: [.capability(Capability<Int>.numbers)],
                provides: [AnyCapability(Capability<Int>.numbers)]
            ),
            module("b", provides: [AnyCapability(Capability<Int>.numbers)])
        ])
        #expect(graph.order == ["b", "a"])
        #expect(graph.requirements["a"]?.first?.providers == ["b"])
    }

    @Test("Dependents are found through other modules, in start-up order")
    func dependents() throws {
        let graph = try DependencyGraph([
            module("a"),
            module("b", needs: [.module("a")]),
            module("c", needs: [.capability(Capability<Int>.number)]),
            module("d", provides: [AnyCapability(Capability<Int>.number)]),
            module("e", needs: [.module("b")])
        ])
        #expect(graph.dependents(of: "a") == ["b", "e"])
        #expect(graph.dependents(of: "d") == ["c"])
        #expect(graph.dependents(of: "e") == [])
    }

    @Test("No modules is an empty order")
    func empty() throws {
        #expect(try order([]) == [])
    }

    // MARK: Mistakes

    @Test("Two modules with one identifier are refused")
    func duplicateModule() {
        #expect(throws: AppError.duplicateModule("a")) { try order([module("a"), module("b"), module("a")]) }
    }

    @Test("A required module that's missing is refused, naming who needs it")
    func missingModule() {
        #expect(throws: AppError.missingModule("ghost", requiredBy: "a")) {
            try order([module("a", needs: [.module("ghost")])])
        }
    }

    @Test("A required capability nobody provides is refused, naming who needs it")
    func missingProvider() {
        #expect(throws: AppError.missingProvider(capability: "number", requiredBy: "checkout")) {
            try order([module("checkout", needs: [.capability(Capability<Int>.number)])])
        }
    }

    @Test("Two providers of a capability that allows one are refused, naming both")
    func duplicateProvider() {
        #expect(throws: AppError.duplicateProvider(capability: "number", modules: ["a", "b"])) {
            try order([
                module("a", provides: [AnyCapability(Capability<Int>.number)]),
                module("b", provides: [AnyCapability(Capability<Int>.number)])
            ])
        }
    }

    @Test("One capability name with two types, or with one and many providers, is refused")
    func conflictingCapability() {
        #expect(throws: AppError.conflictingCapability("number")) {
            try order([
                module("a", provides: [AnyCapability(Capability<Int>.number)]),
                module("b", needs: [.capability(Capability<String>.numberAsText)])
            ])
        }
        #expect(throws: AppError.conflictingCapability("number")) {
            try order([
                module("a", provides: [AnyCapability(Capability<Int>.number)]),
                module("b", provides: [AnyCapability(Capability<Int>("number", allowsManyProviders: true))])
            ])
        }
    }

    @Test("A module that depends on itself is a cycle")
    func selfCycle() {
        #expect(throws: AppError.dependencyCycle(["a", "a"])) { try order([module("a", needs: [.module("a")])]) }
    }

    @Test("A cycle is reported as the circle it makes, from the first module listed in it")
    func cycles() {
        #expect(throws: AppError.dependencyCycle(["a", "b", "a"])) {
            try order([module("a", needs: [.module("b")]), module("b", needs: [.module("a")])])
        }
        #expect(throws: AppError.dependencyCycle(["a", "b", "c", "a"])) {
            try order([
                module("free"),
                module("a", needs: [.module("b")]),
                module("b", needs: [.capability(Capability<Int>.number)]),
                module("c", needs: [.module("a")], provides: [AnyCapability(Capability<Int>.number)])
            ])
        }
    }

    @Test("A module waiting on a cycle isn't reported as part of it")
    func cycleBehindAModule() {
        #expect(throws: AppError.dependencyCycle(["b", "c", "b"])) {
            try order([
                module("a", needs: [.module("b")]),
                module("b", needs: [.module("c")]),
                module("c", needs: [.module("b")])
            ])
        }
    }

    @Test("An optional dependency still counts towards a cycle")
    func optionalCycle() {
        #expect(throws: AppError.dependencyCycle(["a", "b", "a"])) {
            try order([module("a", needs: [.module("b").optional]), module("b", needs: [.module("a")])])
        }
    }

    // MARK: Log

    @Test("The graph logs its order at debug, and the mistake that stopped it at error")
    func log() {
        let sink = InMemoryLogSink()
        _ = try? DependencyGraph([module("a", needs: [.module("ghost").optional]), module("b")], log: testLog(sink))
        _ = try? DependencyGraph([module("a", needs: [.module("a")])], log: testLog(sink))
        let entries = sink.entries
        #expect(entries.allSatisfy { $0.category == "app.graph" })
        #expect(entries.map(\.level) == [.debug, .debug, .error])
        #expect(entries[0].message == "a has no ghost, an optional dependency")
        #expect(entries[1].message == "ordered 2 modules over 0 dependencies")
        #expect(entries[2].message == "couldn't order 1 modules: AppError.dependencyCycle a→a")
    }
}
