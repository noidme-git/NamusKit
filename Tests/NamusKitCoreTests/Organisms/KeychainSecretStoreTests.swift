import Foundation
import Security
import Testing
@testable import NamusKitCore

struct KeychainSecretStoreTests {
    let keychain = FakeKeychain()
    let service = "com.example.tests"

    func makeStore(
        accessGroup: String? = nil,
        protection: KeychainSecretStore.Protection = .afterFirstUnlockThisDeviceOnly
    ) -> KeychainSecretStore {
        KeychainSecretStore(
            service: service,
            accessGroup: accessGroup,
            protection: protection,
            keychain: keychain
        )
    }

    // MARK: Reading

    @Test func readingAKeyWithNoItemGivesNil() throws {
        #expect(try makeStore().load("session") == nil)
    }

    @Test func readingGivesTheSavedSecret() throws {
        keychain.insert(Data("secret".utf8), service: service, account: "session")
        #expect(try makeStore().load("session") == Data("secret".utf8))
    }

    @Test func readingAsksForOneItemsDataInTheDataProtectionKeychainWhetherItSyncsOrNot() throws {
        _ = try makeStore().load("session")
        let expected = FakeKeychain.Request(
            call: .copyMatching,
            itemClass: kSecClassGenericPassword as String,
            service: service,
            account: "session",
            usesDataProtectionKeychain: true,
            returnsData: true,
            matchLimit: kSecMatchLimitOne as String,
            synchronizable: .either
        )
        #expect(keychain.requests == [expected])
    }

    @Test func aReadThatGivesSomethingOtherThanDataThrows() {
        keychain.insert(Data("secret".utf8), service: service, account: "session")
        keychain.readSomethingOtherThanDataNext()
        #expect(throws: CoreError.unexpected(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))) {
            try makeStore().load("session")
        }
    }

    @Test(arguments: [
        (errSecInteractionNotAllowed, CoreError.deviceLocked),
        (errSecMissingEntitlement, CoreError.missingEntitlement),
        (errSecParam, CoreError.unexpected(domain: NSOSStatusErrorDomain, code: Int(errSecParam)))
    ])
    func readFailuresSayWhatWentWrong(status: OSStatus, expected: CoreError) {
        keychain.fail(.copyMatching, with: status)
        #expect(throws: expected) {
            try makeStore().load("session")
        }
    }

    // MARK: Saving

    @Test func savingANewKeyAddsAnItemWithTheStoresProtection() throws {
        try makeStore().save(Data("secret".utf8), to: "session")
        #expect(keychain.calls == [.update, .add])
        let item = try #require(keychain.item(service: service, account: "session"))
        #expect(item == FakeKeychain.Item(
            data: Data("secret".utf8),
            accessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String
        ))
    }

    @Test func savingAnExistingKeyUpdatesItInPlace() throws {
        keychain.insert(Data("old".utf8), service: service, account: "session")
        try makeStore().save(Data("new".utf8), to: "session")
        #expect(keychain.calls == [.update])
        #expect(keychain.item(service: service, account: "session")?.data == Data("new".utf8))
    }

    @Test func savingMovesAnOlderItemToTheStoresProtection() throws {
        keychain.insert(
            Data("old".utf8),
            service: service,
            account: "session",
            accessible: kSecAttrAccessibleWhenUnlocked as String
        )
        try makeStore().save(Data("new".utf8), to: "session")
        let accessible = keychain.item(service: service, account: "session")?.accessible
        #expect(accessible == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func whenAnotherWriterAddsTheItemFirstTheSaveUpdatesIt() throws {
        keychain.letAnotherWriterAddFirst(Data("theirs".utf8))
        try makeStore().save(Data("ours".utf8), to: "session")
        #expect(keychain.calls == [.update, .add, .update])
        #expect(keychain.item(service: service, account: "session")?.data == Data("ours".utf8))
    }

    @Test func aFailedSaveKeepsThePreviousSecret() {
        keychain.insert(Data("old".utf8), service: service, account: "session")
        keychain.fail(.update, with: errSecDiskFull)
        #expect(throws: CoreError.outOfSpace) {
            try makeStore().save(Data("new".utf8), to: "session")
        }
        #expect(keychain.item(service: service, account: "session")?.data == Data("old".utf8))
    }

    @Test func aFailedAddSaysWhatWentWrong() {
        keychain.fail(.add, with: errSecInteractionNotAllowed)
        #expect(throws: CoreError.deviceLocked) {
            try makeStore().save(Data("secret".utf8), to: "session")
        }
        #expect(keychain.item(service: service, account: "session") == nil)
    }

    // MARK: Removing

    @Test func removingAKeyDeletesItsItem() throws {
        keychain.insert(Data("secret".utf8), service: service, account: "session")
        try makeStore().remove("session")
        #expect(keychain.item(service: service, account: "session") == nil)
        #expect(keychain.calls == [.delete])
    }

    @Test func removingAKeyWithNoItemSucceeds() throws {
        try makeStore().remove("session")
        #expect(keychain.calls == [.delete])
    }

    @Test func aFailedRemoveSaysWhatWentWrong() {
        keychain.fail(.delete, with: errSecInteractionNotAllowed)
        #expect(throws: CoreError.deviceLocked) {
            try makeStore().remove("session")
        }
    }

    @Test func removeAllRemovesEveryItemOfTheServiceAndNoOther() throws {
        keychain.insert(Data("1".utf8), service: service, account: "one")
        keychain.insert(Data("2".utf8), service: service, account: "two")
        keychain.insert(Data("3".utf8), service: "com.example.other", account: "one")
        try makeStore().removeAll()
        #expect(keychain.item(service: service, account: "one") == nil)
        #expect(keychain.item(service: service, account: "two") == nil)
        #expect(keychain.item(service: "com.example.other", account: "one") != nil)
    }

    @Test func removeAllAsksForTheWholeServiceInTheDataProtectionKeychain() throws {
        try makeStore().removeAll()
        let request = try #require(keychain.requests.first)
        #expect(request.service == service)
        #expect(request.account == nil)
        #expect(request.usesDataProtectionKeychain == true)
    }

    @Test func removeAllOnAnEmptyServiceSucceeds() throws {
        try makeStore().removeAll()
        #expect(keychain.calls == [.delete])
    }

    // MARK: Access groups and protection

    @Test func theAccessGroupIsPartOfEveryCall() throws {
        let store = makeStore(accessGroup: "TEAMID.com.example.shared")
        try store.save(Data("secret".utf8), to: "session")
        _ = try store.load("session")
        try store.remove("session")
        try store.removeAll()
        #expect(keychain.requests.count == 5)
        #expect(keychain.requests.allSatisfy { $0.accessGroup == "TEAMID.com.example.shared" })
    }

    @Test func aStoreWithAnAccessGroupReachesOnlyThatGroupsItems() throws {
        keychain.insert(Data("own".utf8), service: service, account: "session")
        let shared = makeStore(accessGroup: "TEAMID.com.example.shared")
        #expect(try shared.load("session") == nil)
        try shared.save(Data("shared".utf8), to: "session")
        try shared.removeAll()
        #expect(keychain.item(service: service, account: "session")?.data == Data("own".utf8))
    }

    @Test func aStoreWithoutAnAccessGroupSavesNewItemsInTheAppsDefaultGroup() throws {
        try makeStore().save(Data("secret".utf8), to: "session")
        #expect(keychain.requests.allSatisfy { $0.accessGroup == nil })
        let item = keychain.item(service: service, accessGroup: FakeKeychain.defaultAccessGroup, account: "session")
        #expect(item?.data == Data("secret".utf8))
    }

    /// The keychain's own rule, which the store's documentation warns about: a query without an access group looks in
    /// every group the app belongs to.
    @Test func aStoreWithoutAnAccessGroupReachesTheServicesItemsInEveryGroup() throws {
        let group = "TEAMID.com.example.shared"
        keychain.insert(Data("shared".utf8), service: service, accessGroup: group, account: "session")
        let store = makeStore()
        #expect(try store.load("session") == Data("shared".utf8))
        try store.save(Data("overwritten".utf8), to: "session")
        let overwritten = keychain.item(service: service, accessGroup: group, account: "session")
        #expect(overwritten?.data == Data("overwritten".utf8))
        try store.removeAll()
        #expect(keychain.item(service: service, accessGroup: group, account: "session") == nil)
    }

    @Test func storesWithServicesOfTheirOwnNeverReachEachOthersItems() throws {
        let group = "TEAMID.com.example.shared"
        let own = makeStore()
        let shared = KeychainSecretStore(
            service: "com.example.tests.shared",
            accessGroup: group,
            protection: .afterFirstUnlockThisDeviceOnly,
            keychain: keychain
        )
        try shared.save(Data("shared".utf8), to: "session")
        #expect(try own.load("session") == nil)
        try own.save(Data("own".utf8), to: "session")
        try own.removeAll()
        #expect(try shared.load("session") == Data("shared".utf8))
    }

    @Test(arguments: KeychainSecretStore.Protection.allCases)
    func eachProtectionIsSavedAsItsKeychainValues(protection: KeychainSecretStore.Protection) throws {
        let (accessible, synchronizable): (CFString, Bool) = switch protection {
        case .whenUnlocked: (kSecAttrAccessibleWhenUnlocked, false)
        case .whenUnlockedThisDeviceOnly: (kSecAttrAccessibleWhenUnlockedThisDeviceOnly, false)
        case .afterFirstUnlock: (kSecAttrAccessibleAfterFirstUnlock, false)
        case .afterFirstUnlockThisDeviceOnly: (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, false)
        case .whenPasscodeSetThisDeviceOnly: (kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, false)
        case .whenUnlockedSynced: (kSecAttrAccessibleWhenUnlocked, true)
        case .afterFirstUnlockSynced: (kSecAttrAccessibleAfterFirstUnlock, true)
        }
        try makeStore(protection: protection).save(Data("secret".utf8), to: "session")
        let item = keychain.item(service: service, account: "session", synchronizable: synchronizable)
        #expect(item?.accessible == accessible as String)
        // The update and the add both say whether the item syncs, rather than leave it to the keychain's default.
        #expect(keychain.calls == [.update, .add])
        let syncing: FakeKeychain.Syncing = synchronizable ? .synced : .notSynced
        #expect(keychain.requests.map(\.synchronizable) == [syncing, syncing])
    }

    @Test func theDefaultsKeepItemsOnThisDeviceReadableAfterTheFirstUnlock() {
        let store = KeychainSecretStore(service: service)
        #expect(store.protection == .afterFirstUnlockThisDeviceOnly)
        #expect(store.accessGroup == nil)
    }
}

// MARK: - Items that sync and items that don't

extension KeychainSecretStoreTests {
    @Test func aSyncedProtectionNeverAsksToSyncAnItemThatMustStayOnThisDevice() throws {
        let thisDeviceOnly: Set<String> = [
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String,
            kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String,
            kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly as String
        ]
        var requests: [FakeKeychain.Request] = []
        for protection in KeychainSecretStore.Protection.allCases {
            // A new item, and one an earlier save kept on this device.
            let keychain = FakeKeychain()
            keychain.insert(Data("old".utf8), service: service, account: "kept")
            let store = KeychainSecretStore(
                service: service,
                accessGroup: nil,
                protection: protection,
                keychain: keychain
            )
            try store.save(Data("new".utf8), to: "new")
            try store.save(Data("new".utf8), to: "kept")
            requests += keychain.requests
        }
        let synced = requests.filter { $0.synchronizable == .synced }
        #expect(synced.count > 0)
        for request in synced {
            #expect(thisDeviceOnly.contains(request.accessible ?? "") == false, "\(request)")
        }
    }

    @Test(arguments: [false, true], [
        KeychainSecretStore.Protection.afterFirstUnlockThisDeviceOnly,
        .afterFirstUnlockSynced
    ])
    func readingFindsAnItemWhetherItSyncsOrNot(
        synchronizable: Bool,
        protection: KeychainSecretStore.Protection
    ) throws {
        keychain.insert(Data("secret".utf8), service: service, account: "session", synchronizable: synchronizable)
        #expect(try makeStore(protection: protection).load("session") == Data("secret".utf8))
    }

    @Test(arguments: [
        (false, KeychainSecretStore.Protection.afterFirstUnlockSynced, kSecAttrAccessibleAfterFirstUnlock as String),
        (true, .afterFirstUnlockThisDeviceOnly, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    ])
    func changingWhetherTheStoreSyncsMovesTheItemWithNoTwin(
        wasSynced: Bool,
        protection: KeychainSecretStore.Protection,
        accessible: String
    ) throws {
        keychain.insert(Data("old".utf8), service: service, account: "session", synchronizable: wasSynced)
        try makeStore(protection: protection).save(Data("new".utf8), to: "session")
        #expect(keychain.calls == [.update])
        #expect(keychain.item(service: service, account: "session", synchronizable: wasSynced) == nil)
        let moved = keychain.item(service: service, account: "session", synchronizable: !wasSynced)
        #expect(moved == FakeKeychain.Item(data: Data("new".utf8), accessible: accessible))
    }

    /// Two items under one key, one that syncs and one that doesn't, as another writer could leave them: a save keeps
    /// only the one the store's protection asks for. It deletes only the twin and updates the other in place, so a
    /// save that fails then never loses the secret it was replacing.
    @Test(arguments: [false, true])
    func savingOverAnItemAndItsTwinLeavesOneItem(storeSyncs: Bool) throws {
        keychain.insert(Data("old".utf8), service: service, account: "session", synchronizable: false)
        keychain.insert(Data("old synced".utf8), service: service, account: "session", synchronizable: true)
        let protection: KeychainSecretStore.Protection = storeSyncs ? .afterFirstUnlockSynced : .afterFirstUnlock
        try makeStore(protection: protection).save(Data("new".utf8), to: "session")
        #expect(keychain.calls == [.update, .delete, .update])
        let removal = try #require(keychain.requests.first { $0.call == .delete })
        #expect(removal.synchronizable == (storeSyncs ? .notSynced : .synced))
        #expect(keychain.item(service: service, account: "session", synchronizable: !storeSyncs) == nil)
        let kept = keychain.item(service: service, account: "session", synchronizable: storeSyncs)
        #expect(kept == FakeKeychain.Item(
            data: Data("new".utf8),
            accessible: kSecAttrAccessibleAfterFirstUnlock as String
        ))
    }

    @Test(arguments: [false, true])
    func removingAKeyDeletesItsItemWhetherItSyncsOrNot(synchronizable: Bool) throws {
        keychain.insert(Data("secret".utf8), service: service, account: "session", synchronizable: synchronizable)
        try makeStore().remove("session")
        #expect(keychain.item(service: service, account: "session", synchronizable: synchronizable) == nil)
    }

    @Test func removeAllRemovesItemsThatSyncAndItemsThatDont() throws {
        keychain.insert(Data("1".utf8), service: service, account: "kept", synchronizable: false)
        keychain.insert(Data("2".utf8), service: service, account: "synced", synchronizable: true)
        try makeStore().removeAll()
        #expect(keychain.item(service: service, account: "kept") == nil)
        #expect(keychain.item(service: service, account: "synced", synchronizable: true) == nil)
    }
}

// MARK: - The log

extension LogCoverageTests {
    @Test func aKeychainStoreLogsRemovingATwinThatSyncsTheOtherWay() throws {
        let keychain = FakeKeychain()
        let key = "alice-session"
        keychain.insert(Data("alice-old".utf8), service: "com.example.alice", account: key)
        keychain.insert(
            Data("alice-old-synced".utf8),
            service: "com.example.alice",
            account: key,
            synchronizable: true
        )
        try makeKeychainStore(keychain).save(Data("alice-secret".utf8), to: key)
        expectEntry(
            .warning,
            "core.keychain",
            "Two items under \(token(key)), one synced and one not: removing the one the protection doesn't ask for"
        )
        expectNothingPersonal()
    }
}
