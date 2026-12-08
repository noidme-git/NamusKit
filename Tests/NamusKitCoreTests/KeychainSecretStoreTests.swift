import Foundation
import Security
import Testing
@testable import NamusKitCore

struct KeychainSecretStoreTests {
    let keychain = FakeKeychain()
    let service = "com.example.tests"

    func makeStore(
        accessGroup: String? = nil,
        accessibility: KeychainSecretStore.Accessibility = .afterFirstUnlockThisDeviceOnly
    ) -> KeychainSecretStore {
        KeychainSecretStore(
            service: service,
            accessGroup: accessGroup,
            accessibility: accessibility,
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

    @Test func readingAsksForOneItemsDataInTheDataProtectionKeychain() throws {
        _ = try makeStore().load("session")
        let expected = FakeKeychain.Request(
            call: .copyMatching,
            itemClass: kSecClassGenericPassword as String,
            service: service,
            account: "session",
            usesDataProtectionKeychain: true,
            returnsData: true,
            matchLimit: kSecMatchLimitOne as String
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

    @Test func savingANewKeyAddsAnItemWithTheStoresAccessibility() throws {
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

    @Test func savingMovesAnOlderItemToTheStoresAccessibility() throws {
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

    // MARK: Access groups and accessibility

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
            accessibility: .afterFirstUnlockThisDeviceOnly,
            keychain: keychain
        )
        try shared.save(Data("shared".utf8), to: "session")
        #expect(try own.load("session") == nil)
        try own.save(Data("own".utf8), to: "session")
        try own.removeAll()
        #expect(try shared.load("session") == Data("shared".utf8))
    }

    @Test(arguments: KeychainSecretStore.Accessibility.allCases)
    func eachAccessibilityIsSavedAsItsKeychainValue(accessibility: KeychainSecretStore.Accessibility) throws {
        let expected: CFString = switch accessibility {
        case .whenUnlocked: kSecAttrAccessibleWhenUnlocked
        case .whenUnlockedThisDeviceOnly: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        case .afterFirstUnlock: kSecAttrAccessibleAfterFirstUnlock
        case .afterFirstUnlockThisDeviceOnly: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        case .whenPasscodeSetThisDeviceOnly: kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly
        }
        try makeStore(accessibility: accessibility).save(Data("secret".utf8), to: "session")
        #expect(keychain.item(service: service, account: "session")?.accessible == expected as String)
    }

    @Test func theDefaultsKeepItemsOnThisDeviceReadableAfterTheFirstUnlock() {
        let store = KeychainSecretStore(service: service)
        #expect(store.accessibility == .afterFirstUnlockThisDeviceOnly)
        #expect(store.accessGroup == nil)
    }
}
