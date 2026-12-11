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
                registry.add(
                    Capability("note.save", parameters: [ParameterDeclaration("body", .text)], effects: [.storage]) { _ in .null }
                )
                registry.add(RecordType("bad name", fields: [RecordType.Field("id", .id)]))
                registry.add(RecordType("Empty", fields: []))
                registry.add(RecordType("Owner", fields: [RecordType.Field("pet", .named("Pet"))]))
                registry.add(NativeScreen("scanner", parameters: [ParameterDeclaration("mode", .named("Mode"))]))
                return registry
            }()
        )
        let expected: [Diagnostic.Code] = [
            .invalidFormat, .invalidFormat, .invalidFormat, .invalidType, .unknownType, .unknownType, .unknownProperty,
            .duplicateName, .duplicateName
        ]
        let found: [String] = vocabulary.problems.map(\.code.number).sorted()
        #expect(found == expected.map(\.number).sorted())
        #expect(vocabulary.capabilities.isEmpty)
        #expect(vocabulary.nativeScreens.isEmpty)
        #expect(vocabulary.components["Card"] == nil)
        #expect(vocabulary.problems.allSatisfy { $0.file == Vocabulary.registryFile })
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

    @Test func moneyAndCommunicationRunOneCallAtATimeUnlessToldOtherwise() {
        let capabilities = TestVocabulary.standard.capabilities
        #expect(capabilities["purchase.buy"]?.exclusivity == .exclusive)
        #expect(capabilities["message.send"]?.exclusivity == .exclusive)
        #expect(capabilities["conversation.markRead"]?.exclusivity == .concurrent)
        let overlapping = Capability("message.react", effects: [.communication], exclusivity: .concurrent) { _ in .null }
        #expect(overlapping.exclusivity == .concurrent)
    }
}

@Suite struct HashLockTests {
    let project = TestProject.minimal

    @Test func aDigestIsSHA256InBase64URL() {
        // The SHA-256 of no bytes.
        #expect(HashLock.digest(of: Data()) == "sha256-47DEQpj8HBSa-_TImW-5JCeuQeRkm5NMpJWZG3hSuFU")
    }

    @Test func theLockListsEveryFileButItselfAndTheFixtures() throws {
        let files = project.with("fixtures/sample.json", "{}").projectFiles.contents
        let lock = HashLock().lockFile(for: files, renderer: "0.1.0")
        guard case .lock(let read) = try DefinitionReader().read(lock, path: HashLock.fileName) else {
            Issue.record("The lock isn't read as a lock")
            return
        }
        #expect(Set(read.files.keys) == Set(files.keys).subtracting(["fixtures/sample.json"]))
        #expect(read.renderer == "0.1.0")
    }

    @Test func theSameFilesGiveTheSameLock() {
        let files = project.projectFiles.contents
        #expect(
            HashLock().lockFile(for: files, renderer: "0.1.0") == HashLock().lockFile(for: files, renderer: "0.1.0")
        )
    }

    @Test func aLockedProjectPasses() {
        #expect(HashLock().verify(project.lockedFiles, reader: DefinitionReader()).isEmpty)
    }

    @Test func aProjectWithNoLockIsRefused() {
        #expect(HashLock().verify(project.projectFiles, reader: DefinitionReader()).map(\.code) == [.lockMissing])
    }

    @Test func aChangedFileIsRefused() {
        var files = project.lockedFiles
        files.contents["screens/home.namus.json"]?.append(contentsOf: Data(" ".utf8))
        #expect(HashLock().verify(files, reader: DefinitionReader()).map(\.code) == [.hashMismatch])
    }

    @Test func aFileTheLockDoesntListIsRefused() {
        var files = project.lockedFiles
        files.contents["screens/extra.namus.json"] = Data("{}".utf8)
        #expect(HashLock().verify(files, reader: DefinitionReader()).map(\.code) == [.unlockedFile])
    }

    @Test func aFileTheLockListsThatsGoneIsRefused() {
        var files = project.lockedFiles
        files.contents["themes/brand.namus.json"] = nil
        #expect(HashLock().verify(files, reader: DefinitionReader()).map(\.code) == [.lockedFileMissing])
    }

    @Test func aLockThatIsntALockIsRefused() {
        var files = project.projectFiles
        files.contents[HashLock.fileName] = Data(TestProject.theme.utf8)
        #expect(HashLock().verify(files, reader: DefinitionReader()).map(\.code) == [.kindMismatch])
    }

    @Test func fixturesNeedNoLockEntry() {
        var files = project.lockedFiles
        files.contents["fixtures/new.json"] = Data("[]".utf8)
        #expect(HashLock().verify(files, reader: DefinitionReader()).isEmpty)
    }

    @Test(arguments: ExampleProjects.names)
    func theExamplesLocksMatchTheirFiles(name: String) throws {
        let files = try ExampleProjects.files(name)
        #expect(HashLock().verify(files, reader: DefinitionReader()).isEmpty)
        #expect(HashLock().lockFile(for: files.contents, renderer: "0.1.0") == files.contents[HashLock.fileName])
    }
}
