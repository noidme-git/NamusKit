import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing

@Suite(.timeLimit(.minutes(1))) struct FaultInjectingSecretStoreTests {
    @Test func withoutAFailureItKeepsSecretsInTheStoreUnderneath() throws {
        let base = InMemorySecretStore()
        let secrets = FaultInjectingSecretStore(base)

        try secrets.save(Data([1, 2, 3]), to: "token")
        #expect(try secrets.load("token") == Data([1, 2, 3]))
        #expect(base.load("token") == Data([1, 2, 3]))

        try secrets.remove("token")
        #expect(try secrets.load("token") == nil)
    }

    @Test func aFailingOperationThrowsTheChosenErrorAndChangesNothing() throws {
        let secrets = FaultInjectingSecretStore()
        try secrets.save(Data([1]), to: "token")
        secrets.fail([.save, .remove], with: CoreError.outOfSpace)

        #expect(throws: CoreError.outOfSpace) { try secrets.save(Data([2]), to: "token") }
        #expect(throws: CoreError.outOfSpace) { try secrets.remove("token") }
        #expect(try secrets.load("token") == Data([1]))
    }

    @Test func everyOperationFailsWhenNoneIsNamed() {
        let secrets = FaultInjectingSecretStore()
        secrets.fail(with: CoreError.deviceLocked)

        #expect(throws: CoreError.deviceLocked) { try secrets.load("token") }
        #expect(throws: CoreError.deviceLocked) { try secrets.save(Data(), to: "token") }
        #expect(throws: CoreError.deviceLocked) { try secrets.remove("token") }
    }

    @Test func stoppingFailingMakesEveryOperationWorkAgain() throws {
        let secrets = FaultInjectingSecretStore()
        secrets.fail(with: PlannedFailure())
        secrets.stopFailing()

        try secrets.save(Data([9]), to: "token")
        #expect(try secrets.load("token") == Data([9]))
    }

    @Test func aLaterFailureReplacesAnEarlierOneForTheSameOperation() {
        let secrets = FaultInjectingSecretStore()
        secrets.fail([.load], with: CoreError.deviceLocked)
        secrets.fail([.load], with: CoreError.permissionDenied)
        #expect(throws: CoreError.permissionDenied) { try secrets.load("token") }
    }

    @Test func everyCallIsCountedFailedOnesToo() throws {
        let secrets = FaultInjectingSecretStore()
        _ = try secrets.load("a")
        secrets.fail([.load], with: PlannedFailure())
        _ = try? secrets.load("a")
        try secrets.save(Data(), to: "a")

        #expect(secrets.callCount(of: .load) == 2)
        #expect(secrets.callCount(of: .save) == 1)
        #expect(secrets.callCount(of: .remove) == 0)
    }

    @Test func aCallUnderWayIsCountedOnlyOnceItReturns() async throws {
        let held = HeldStore()
        let secrets = FaultInjectingSecretStore(held)
        let saving = Task { try secrets.save(Data([1]), to: "token") }
        await held.waitUntilHeld()
        // The save is under way, and the store underneath holds nothing yet.
        #expect(secrets.callCount(of: .save) == 0)
        #expect(try secrets.load("token") == nil)

        held.release()
        try await saving.value
        #expect(secrets.callCount(of: .save) == 1)
        #expect(try secrets.load("token") == Data([1]))
    }
}

@Suite(.timeLimit(.minutes(1))) struct FaultInjectingFileStoreTests {
    @Test func withoutAFailureItKeepsFilesInTheStoreUnderneath() throws {
        let base = InMemoryFileStore()
        let files = FaultInjectingFileStore(base)

        try files.save(Data("a".utf8), to: "notes/a.txt")
        try files.save(Data("b".utf8), to: "notes/b.txt")
        #expect(try files.load("notes/a.txt") == Data("a".utf8))
        #expect(try files.contentsOfDirectory(at: "notes") == ["a.txt", "b.txt"])
        #expect(try base.load("notes/b.txt") == Data("b".utf8))

        try files.remove("notes/a.txt")
        #expect(try files.contentsOfDirectory(at: "notes") == ["b.txt"])
        try files.removeAll()
        #expect(try files.contentsOfDirectory(at: "") == [])
    }

    @Test func theStoreUnderneathStillAppliesItsPathRules() {
        let files = FaultInjectingFileStore()
        #expect(throws: CoreError.invalidPath("../escape")) { try files.save(Data(), to: "../escape") }
    }

    @Test func aFailureTheTestSetComesBeforeThePathRules() {
        let files = FaultInjectingFileStore()
        files.fail([.save], with: CoreError.deviceLocked)
        #expect(throws: CoreError.deviceLocked) { try files.save(Data(), to: "../escape") }
    }

    @Test func aFullDiskFailsSavesButStillReadsAndLists() throws {
        let files = FaultInjectingFileStore()
        try files.save(Data("kept".utf8), to: "draft.txt")
        files.fail([.save], with: CoreError.outOfSpace)

        #expect(throws: CoreError.outOfSpace) { try files.save(Data("new".utf8), to: "draft.txt") }
        #expect(try files.load("draft.txt") == Data("kept".utf8))
        #expect(try files.contentsOfDirectory(at: "") == ["draft.txt"])
    }

    @Test func eachOperationCanFailOnItsOwn() throws {
        let files = FaultInjectingFileStore()
        for operation in FaultInjectingFileStore.Operation.allCases {
            files.stopFailing()
            files.fail([operation], with: PlannedFailure())
            #expect(throws: PlannedFailure()) { try call(operation, on: files) }
            let others = FaultInjectingFileStore.Operation.allCases.filter { $0 != operation }
            for other in others {
                try call(other, on: files)
            }
        }
    }

    @Test func everyCallIsCountedFailedOnesToo() throws {
        let files = FaultInjectingFileStore()
        files.fail([.contentsOfDirectory], with: PlannedFailure())
        _ = try? files.contentsOfDirectory(at: "")
        _ = try? files.contentsOfDirectory(at: "")
        try files.removeAll()
        // Failed by the store underneath, whose path rules refuse it, rather than by the test.
        #expect(throws: CoreError.invalidPath("../escape")) { try files.save(Data(), to: "../escape") }

        #expect(files.callCount(of: .contentsOfDirectory) == 2)
        #expect(files.callCount(of: .removeAll) == 1)
        #expect(files.callCount(of: .save) == 1)
        #expect(files.callCount(of: .load) == 0)
    }

    @Test func aCallUnderWayIsCountedOnlyOnceItReturns() async throws {
        let held = HeldStore()
        let files = FaultInjectingFileStore(held)
        let saving = Task { try files.save(Data("a".utf8), to: "notes/a.txt") }
        await held.waitUntilHeld()
        // The save is under way, and the store underneath holds nothing yet.
        #expect(files.callCount(of: .save) == 0)
        #expect(try files.load("notes/a.txt") == nil)

        held.release()
        try await saving.value
        #expect(files.callCount(of: .save) == 1)
        #expect(try files.load("notes/a.txt") == Data("a".utf8))
    }

    /// Calls `operation` on `files` with a valid path.
    private func call(_ operation: FaultInjectingFileStore.Operation, on files: FaultInjectingFileStore) throws {
        switch operation {
        case .load: _ = try files.load("file.txt")
        case .save: try files.save(Data(), to: "file.txt")
        case .remove: try files.remove("file.txt")
        case .contentsOfDirectory: _ = try files.contentsOfDirectory(at: "")
        case .removeAll: try files.removeAll()
        }
    }
}
