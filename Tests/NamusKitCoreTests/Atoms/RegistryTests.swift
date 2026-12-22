import Testing
@testable import NamusKitCore

struct RegistryTests {
    struct Section: Identifiable, Sendable, Equatable {
        let id: String
        var title: String
    }

    struct BackgroundJob: Identifiable, Sendable, Equatable {
        let id: Int
    }

    @Test func entriesComeBackInTheOrderTheyWereAdded() {
        var registry = Registry()
        registry.add(Section(id: "privacy", title: "Privacy"))
        registry.add(Section(id: "calls", title: "Calls"))
        registry.add(Section(id: "about", title: "About"))
        #expect(registry.entries(of: Section.self).map(\.id) == ["privacy", "calls", "about"])
    }

    @Test func entriesAreKeptPerType() {
        var registry = Registry()
        registry.add(Section(id: "privacy", title: "Privacy"))
        registry.add(BackgroundJob(id: 1))
        registry.add(DataWipe.Step("messages") {})
        #expect(registry.entries(of: Section.self) == [Section(id: "privacy", title: "Privacy")])
        #expect(registry.entries(of: BackgroundJob.self) == [BackgroundJob(id: 1)])
        #expect(registry.entries(of: DataWipe.Step.self).map(\.id) == ["messages"])
    }

    @Test func aTypeWithNothingAddedHasNoEntries() {
        #expect(Registry().entries(of: Section.self).isEmpty)
    }

    @Test func anEntryWithTheSameIDReplacesTheEarlierOneWhereItWas() {
        var registry = Registry()
        registry.add(Section(id: "privacy", title: "Privacy"))
        registry.add(Section(id: "calls", title: "Calls"))
        registry.add(Section(id: "privacy", title: "Privacy and Safety"))
        #expect(registry.entries(of: Section.self) == [
            Section(id: "privacy", title: "Privacy and Safety"),
            Section(id: "calls", title: "Calls")
        ])
    }

    @Test func anEntryOfATypeNeverReplacedIsKeptAfterOneWithTheSameID() {
        struct Job: Registry.Unreplaceable, Equatable {
            let id: String
            let owner: String
        }
        var registry = Registry()
        registry.add(Job(id: "sync", owner: "first store"))
        registry.add(Job(id: "upload", owner: "first store"))
        registry.add(Job(id: "sync", owner: "second store"))
        #expect(registry.entries(of: Job.self) == [
            Job(id: "sync", owner: "first store"),
            Job(id: "upload", owner: "first store"),
            Job(id: "sync", owner: "second store")
        ])
    }

    @Test func theSameIDInAnotherTypeIsAnotherEntry() {
        struct Other: Identifiable, Sendable {
            let id: String
        }
        var registry = Registry()
        registry.add(Section(id: "shared", title: "Section"))
        registry.add(Other(id: "shared"))
        #expect(registry.entries(of: Section.self).count == 1)
        #expect(registry.entries(of: Other.self).count == 1)
    }

    @Test func copiesAreIndependent() {
        var original = Registry()
        original.add(BackgroundJob(id: 1))
        var copy = original
        copy.add(BackgroundJob(id: 2))
        #expect(original.entries(of: BackgroundJob.self) == [BackgroundJob(id: 1)])
        #expect(copy.entries(of: BackgroundJob.self) == [BackgroundJob(id: 1), BackgroundJob(id: 2)])
    }

    @Test func theTypeCanComeFromTheContext() {
        var registry = Registry()
        registry.add(BackgroundJob(id: 7))
        let jobs: [BackgroundJob] = registry.entries()
        #expect(jobs == [BackgroundJob(id: 7)])
    }

    @Test func kitsAddThemselvesThroughAFunctionOfTheirOwn() {
        struct MessagesKit {
            func register(into registry: inout Registry) {
                registry.add(DataWipe.Step("messages") {})
                registry.add(Section(id: "messages", title: "Messages"))
            }
        }
        var registry = Registry()
        MessagesKit().register(into: &registry)
        #expect(registry.entries(of: DataWipe.Step.self).map(\.id) == ["messages"])
        #expect(registry.entries(of: Section.self).map(\.id) == ["messages"])
    }
}
