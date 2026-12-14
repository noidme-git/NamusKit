import Foundation
import NamusKitCore
import Testing
@testable import NamusKitLanguage

/// What a vocabulary keeps out, and how the lock binds a project to the files a build checked.
@Suite struct VocabularyTests {
    @Test func theLanguagesOwnComponentsAreAlwaysThere() {
        let vocabulary = Vocabulary()
        #expect(Set(vocabulary.components.keys) == [.forEach, .dataPhase, .fragment])
        #expect(vocabulary.problems.isEmpty)
    }

    @Test func theTestRegistrationsAreValid() {
        #expect(TestVocabulary.standard.problems.isEmpty)
        #expect(TestVocabulary.standard.providers.count == 2)
        #expect(TestVocabulary.standard.records["MessageRow"] != nil)
    }

    @Test func aRegistrationThatBreaksTheRulesIsKeptOutAndReported() {
        let vocabulary = Vocabulary(
            registry: {
                var registry = Registry()
                registry.add(ComponentSchema("ForEach"))
                registry.add(ComponentSchema("Card", accessibleName: .required(property: "title")))
                registry.add(Capability("api.send", effects: [.network]) { _ in .null })
                registry.add(Capability("send", effects: [.network]) { _ in .null })
                let body = ParameterDeclaration("body", .text)
                registry.add(Capability("note.save", parameters: [body], effects: [.storage]) { _ in .null })
                registry.add(RecordType("bad name", fields: [RecordType.Field("id", .id)]))
                registry.add(RecordType("Empty", fields: []))
                registry.add(RecordType("Owner", fields: [RecordType.Field("pet", .named("Pet"))]))
                registry.add(NativeScreen("scanner", parameters: [ParameterDeclaration("mode", .named("Mode"))]))
                return registry
            }()
        )
        let expected: [Diagnostic.Code] = [
            .invalidFormat, .invalidFormat, .invalidFormat, .invalidType, .unknownType, .unknownType, .unknownProperty,
            .reservedName, .reservedName
        ]
        let found: [String] = vocabulary.problems.map(\.code.number).sorted()
        #expect(found == expected.map(\.number).sorted())
        #expect(vocabulary.capabilities.isEmpty)
        #expect(vocabulary.nativeScreens.isEmpty)
        #expect(vocabulary.components["Card"] == nil)
        #expect(vocabulary.problems.allSatisfy { $0.file == Vocabulary.registryFile })
    }

    @Test func noCapabilityIsRegisteredInAnAreaOfTheLanguagesOwnActions() {
        let names: [QualifiedName] = ["navigate.push", "state.sett", "navigate.forward", "data.export", "theme.pick"]
        let vocabulary = Vocabulary(
            registry: {
                var registry = Registry()
                for name in names { registry.add(Capability(name, effects: [.storage]) { _ in .null }) }
                registry.add(Capability("navigation.share", effects: [.storage]) { _ in .null })
                return registry
            }()
        )
        #expect(vocabulary.problems.map(\.code) == Array(repeating: .reservedName, count: names.count))
        #expect(Set(vocabulary.capabilities.keys) == ["navigation.share"])
    }

    @Test func theGrammarListsExactlyTheLanguagesOwnActions() {
        guard case .tagged(let tagged) = Grammar.action else {
            Issue.record("An action is a tagged shape")
            return
        }
        #expect(Set(tagged.cases.map(\.value)) == Action.builtInNames)
    }

    @Test func aProviderWhoseItemTypeIsDeclaredTwiceDifferentlyIsKeptOut() {
        let vocabulary = TestVocabulary.vocabulary { registry in
            registry.add(RecordType("MessageRow", fields: [RecordType.Field("id", .id)]))
        }
        #expect(vocabulary.problems.map(\.code) == [.duplicateName])
    }

    @Test func twoKitsRegisteringOneNameAreReportedAndTheFirstIsKept() {
        let vocabulary = TestVocabulary.vocabulary { registry in
            registry.add(Capability("purchase.buy", effects: [.money]) { _ in .bool(false) })
            registry.add(ComponentSchema("Button"))
            registry.add(NativeScreen("camera"))
            registry.add(
                DataProvider("messages.timeline", item: TestVocabulary.messageRow) { _ in
                    AsyncThrowingStream { $0.finish() }
                }
            )
        }
        #expect(vocabulary.problems.map(\.code) == [.duplicateName, .duplicateName, .duplicateName, .duplicateName])
        #expect(vocabulary.capabilities["purchase.buy"]?.parameters.map(\.name) == ["productID"])
        #expect(vocabulary.components["Button"]?.events == [.tap])
        #expect(vocabulary.nativeScreens["camera"]?.parameters.count == 1)
        #expect(vocabulary.providers["messages.timeline"]?.isPaged == true)
    }

    @Test func anIdenticalTypeMayBeRegisteredByTwoKits() {
        let vocabulary = TestVocabulary.vocabulary { registry in registry.add(TestVocabulary.deliveryStatus) }
        #expect(vocabulary.problems.isEmpty)
    }

    @Test func aCapabilityAPersonMustStartCantRunOnAnyEvent() {
        let vocabulary = TestVocabulary.vocabulary { registry in
            registry.add(Capability("call.start", effects: [.communication], trigger: .anyEvent) { _ in .null })
            registry.add(Capability("photo.take", effects: [.camera], trigger: .anyEvent) { _ in .null })
            registry.add(Capability("cache.trim", effects: [.storage], trigger: .anyEvent) { _ in .null })
        }
        #expect(vocabulary.problems.map(\.code) == [.userActionRequired, .userActionRequired])
        #expect(vocabulary.capabilities["cache.trim"] != nil)
        #expect(vocabulary.capabilities["call.start"] == nil)
    }

    /// A capability is given the renderer's standard time unless it states its own: a time of its own, or none for one
    /// that waits on the person. A time of zero or less is kept out and reported, since every call would fail at once.
    @Test func aCapabilityStatesItsOwnTimeoutOrTakesTheStandardOne() {
        let vocabulary = TestVocabulary.vocabulary { registry in
            registry.add(Capability("file.export", effects: [.storage], timeout: .after(.seconds(120))) { _ in .null })
            registry.add(Capability("checkout.pay", effects: [.money], timeout: .never) { _ in .null })
            registry.add(Capability("cache.trim", effects: [.storage], timeout: .after(.zero)) { _ in .null })
            registry.add(Capability("cache.fill", effects: [.storage], timeout: .after(.seconds(-1))) { _ in .null })
        }
        #expect(vocabulary.capabilities["message.send"]?.timeout == .standard)
        #expect(vocabulary.capabilities["file.export"]?.timeout == .after(.seconds(120)))
        #expect(vocabulary.capabilities["checkout.pay"]?.timeout == .never)
        #expect(vocabulary.capabilities["cache.trim"] == nil)
        #expect(vocabulary.capabilities["cache.fill"] == nil)
        let refused = vocabulary.problems.map { "\($0.code.number) \($0.pointer)" }.sorted()
        #expect(refused == ["N0110 /capabilities/cache.fill/timeout", "N0110 /capabilities/cache.trim/timeout"])
    }

    @Test func moneyAndCommunicationRunOneCallAtATimeUnlessToldOtherwise() {
        let capabilities = TestVocabulary.standard.capabilities
        #expect(capabilities["purchase.buy"]?.exclusivity == .exclusive)
        #expect(capabilities["message.send"]?.exclusivity == .exclusive)
        #expect(capabilities["conversation.markRead"]?.exclusivity == .concurrent)
        let overlapping = Capability("message.react", effects: [.communication], exclusivity: .concurrent) { _ in
            .null
        }
        #expect(overlapping.exclusivity == .concurrent)
    }

    /// What a capability touches.
    struct Touches: Sendable, CustomTestStringConvertible {
        let effects: Set<Capability.Effect>
        let permission: SystemPermission?
        var testDescription: String {
            "\(effects.map(\.rawValue).sorted().joined(separator: ", ")); \(permission?.rawValue ?? "no permission")"
        }
    }

    /// A result whose registration doesn't say how sensitive it is holds personal data, whatever the capability
    /// touches: the check fails closed. Only what the kit states, that the result follows its arguments or that it
    /// vouches for it, lets the result go anywhere else.
    @Test(arguments: [
        Touches(effects: [.location], permission: nil),
        Touches(effects: [.contacts], permission: nil),
        Touches(effects: [.camera, .storage], permission: nil),
        Touches(effects: [.microphone], permission: nil),
        Touches(effects: [.storage], permission: .location),
        Touches(effects: [.network], permission: .contacts),
        Touches(effects: [.storage], permission: nil),
        Touches(effects: [.network, .money], permission: .notifications)
    ])
    func aResultIsSensitiveUnlessItsRegistrationSaysOtherwise(touches: Touches) {
        let unstated = Capability(
            "place.read", result: .string, effects: touches.effects, permission: touches.permission
        ) { _ in .null }
        #expect(unstated.resultSensitivity == .always)
        for stated in [Capability.ResultSensitivity.followsArguments, .never] {
            let capability = Capability(
                "place.read", result: .string, resultSensitivity: stated, effects: touches.effects,
                permission: touches.permission
            ) { _ in .null }
            #expect(capability.resultSensitivity == stated)
        }
    }
}

@Suite struct LockfileTests {
    let project = TestProject.minimal

    @Test func aDigestIsSHA256InBase64URL() {
        // The SHA-256 of no bytes.
        #expect(Lockfile.digest(of: Data()) == "sha256-47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU")
    }

    @Test func theLockListsEveryFileButItselfAndTheFixtures() throws {
        let files = project.with("fixtures/sample.json", "{}").projectFiles.contents
        let lock = Lockfile().contents(for: files)
        guard case .lock(let read) = try DefinitionReader().read(lock, path: Lockfile.fileName) else {
            Issue.record("The lock isn't read as a lock")
            return
        }
        #expect(Set(read.files.keys) == Set(files.keys).subtracting(["fixtures/sample.json"]))
    }

    @Test func theSameFilesGiveTheSameLock() {
        let files = project.projectFiles.contents
        #expect(
            Lockfile().contents(for: files) == Lockfile().contents(for: files)
        )
    }

    @Test func aLockedProjectPasses() {
        #expect(Lockfile().verify(project.lockedFiles, reader: DefinitionReader()).isEmpty)
    }

    @Test func aProjectWithNoLockIsRefused() {
        #expect(Lockfile().verify(project.projectFiles, reader: DefinitionReader()).map(\.code) == [.lockMissing])
    }

    @Test func aChangedFileIsRefused() {
        var files = project.lockedFiles
        files.contents["screens/home.namus.json"]?.append(contentsOf: Data(" ".utf8))
        #expect(Lockfile().verify(files, reader: DefinitionReader()).map(\.code) == [.hashMismatch])
    }

    @Test func aFileTheLockDoesntListIsRefused() {
        var files = project.lockedFiles
        files.contents["screens/extra.namus.json"] = Data("{}".utf8)
        #expect(Lockfile().verify(files, reader: DefinitionReader()).map(\.code) == [.unlockedFile])
    }

    @Test func aFileTheLockListsThatsGoneIsRefused() {
        var files = project.lockedFiles
        files.contents["themes/brand.namus.json"] = nil
        #expect(Lockfile().verify(files, reader: DefinitionReader()).map(\.code) == [.lockedFileMissing])
    }

    @Test func aLockThatIsntALockIsRefused() {
        var files = project.projectFiles
        files.contents[Lockfile.fileName] = Data(TestProject.theme.utf8)
        #expect(Lockfile().verify(files, reader: DefinitionReader()).map(\.code) == [.kindMismatch])
    }

    @Test func fixturesNeedNoLockEntry() {
        var files = project.lockedFiles
        files.contents["fixtures/new.json"] = Data("[]".utf8)
        #expect(Lockfile().verify(files, reader: DefinitionReader()).isEmpty)
    }

    @Test(arguments: ExampleProjects.names)
    func theExamplesLocksMatchTheirFiles(name: String) throws {
        let files = try ExampleProjects.files(name)
        #expect(Lockfile().verify(files, reader: DefinitionReader()).isEmpty)
        #expect(Lockfile().contents(for: files.contents) == files.contents[Lockfile.fileName])
    }
}
