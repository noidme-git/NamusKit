import Foundation
import Security

/// A secret store backed by the keychain: one generic-password item per key, all under one service.
///
/// Saving updates an existing item in place, so a failed save never loses the secret it was replacing, and every save
/// also applies the store's ``protection``, so items saved under an older setting move to the current one, to sync or
/// to stop. Reads, saves and removals reach a key's item whether it syncs or not. Removing a key that isn't there
/// succeeds.
///
/// A store with an ``accessGroup`` reaches only that group's items. A store without one saves new items in the app's
/// default access group, but the keychain looks for the service's items in every group the app belongs to, so the
/// store also reads, saves over and removes those. Give a store that shares its items a service of its own.
///
/// The store uses the data protection keychain on the Mac as well as on iPhone, so it behaves the same on both. On
/// the Mac that needs a signed app with a keychain entitlement; without one, calls throw
/// ``CoreError/missingEntitlement``.
///
/// Keychain items outlive the app: deleting the app leaves them behind for the next install. Use ``removeAll()`` in
/// a data wipe.
///
/// ```swift
/// let secrets = KeychainSecretStore(service: "com.example.app.tokens")
/// try secrets.save(Data(token.utf8), to: "session")
/// ```
public struct KeychainSecretStore: SecretStore {
    /// When the keychain lets the app read an item, and whether the item can leave this device: the data protection
    /// an item gets, as ``DiskFileStore/protection`` is for files. The cases keep the keychain's own names, and those
    /// that end in `Synced` add the keychain's syncing to the person's other devices.
    ///
    /// A synced item leaves the device. iCloud Keychain encrypts it end to end and copies it to the person's other
    /// devices, so losing this one no longer loses it, but it's kept wherever their iCloud Keychain is. For a key that
    /// holds the person's account, that's a custody choice each app makes. Removing a synced item removes it from
    /// every one of those devices, as ``KeychainSecretStore/removeAll()`` does in a data wipe.
    public enum Protection: Sendable, CaseIterable {
        /// Readable while the device is unlocked. Moves to a new device with an encrypted backup.
        case whenUnlocked
        /// Readable while the device is unlocked. Never leaves this device.
        case whenUnlockedThisDeviceOnly
        /// Readable from the first unlock after the device starts until it restarts. Moves to a new device with an
        /// encrypted backup.
        case afterFirstUnlock
        /// Readable from the first unlock after the device starts until it restarts. Never leaves this device.
        ///
        /// The default: background work, such as a push or a Bluetooth wake while the device is locked, can read it.
        case afterFirstUnlockThisDeviceOnly
        /// Readable while the device is unlocked, and only while it has a passcode: removing the passcode deletes
        /// the item. Never leaves this device.
        case whenPasscodeSetThisDeviceOnly
        /// Readable while the device is unlocked. Syncs through iCloud Keychain to the person's other devices.
        case whenUnlockedSynced
        /// Readable from the first unlock after the device starts until it restarts. Syncs through iCloud Keychain to
        /// the person's other devices.
        case afterFirstUnlockSynced
    }

    /// The service every item is saved under, such as "com.example.app.tokens".
    public let service: String
    /// The keychain access group the store's items are in, to share them with the app's extensions or other apps from
    /// the same team, or nil for none.
    ///
    /// Without one, new items go to the app's default access group, and reads, saves and removals reach the service's
    /// items in every group the app belongs to. Give a store that shares its items a service of its own, so a store
    /// without an access group never reaches them.
    public let accessGroup: String?
    /// When the keychain lets the app read the items this store saves.
    public let protection: Protection

    private let keychain: any KeychainCalls
    private let log: Log

    /// Creates a store for the items under `service`.
    ///
    /// - Parameters:
    ///   - service: The service every item is saved under, such as "com.example.app.tokens".
    ///   - accessGroup: The keychain access group to share the items in, or nil for none; see ``accessGroup``.
    ///   - protection: When the items can be read; `.afterFirstUnlockThisDeviceOnly` by default.
    ///   - log: Where the store writes what it reads, saves and removes, and what fails, under "core.keychain". Keys
    ///     are written redacted, and secrets never.
    public init(
        service: String,
        accessGroup: String? = nil,
        protection: Protection = .afterFirstUnlockThisDeviceOnly,
        log: Log = .disabled
    ) {
        self.init(
            service: service,
            accessGroup: accessGroup,
            protection: protection,
            keychain: SystemKeychain(),
            log: log
        )
    }

    /// Creates a store that makes its keychain calls through `keychain`, for tests.
    init(
        service: String,
        accessGroup: String?,
        protection: Protection,
        keychain: any KeychainCalls,
        log: Log = .disabled
    ) {
        self.service = service
        self.accessGroup = accessGroup
        self.protection = protection
        self.keychain = keychain
        var log = log
        log.category = "core.keychain"
        self.log = log
    }

    /// The secret saved under `key`, or nil when there's none.
    ///
    /// - Throws: ``CoreError/deviceLocked`` while the device is locked and the item isn't readable yet;
    ///   ``CoreError/missingEntitlement``, or ``CoreError/unexpected(domain:code:)``.
    public func load(_ key: String) throws -> Data? {
        var query = itemQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let (status, result) = keychain.copyMatching(query)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else {
                let failure = CoreError.unexpected(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))
                log.error("The item under \(redacted: key) holds something other than data: \(failure)")
                throw failure
            }
            log.debug("Loaded the secret under \(redacted: key)")
            return data
        case errSecItemNotFound:
            log.debug("No secret under \(redacted: key)")
            return nil
        default:
            let failure = Self.error(for: status)
            log.error("Couldn't load the secret under \(redacted: key): \(failure)")
            throw failure
        }
    }

    /// Saves `data` under `key`, replacing what was there.
    ///
    /// - Throws: ``CoreError/deviceLocked``, ``CoreError/missingEntitlement``, ``CoreError/outOfSpace``, or
    ///   ``CoreError/unexpected(domain:code:)``. A failed save leaves the previous secret in place.
    public func save(_ data: Data, to key: String) throws {
        let query = itemQuery(for: key)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: protection.attributes.accessible,
            kSecAttrSynchronizable as String: protection.attributes.synchronizable
        ]
        var status = update(query, with: attributes, key: key)
        if status == errSecItemNotFound {
            log.debug("No item under \(redacted: key) to update: adding one")
            status = keychain.add(query.merging(attributes) { _, new in new })
            // Another writer added the item between the update and the add: update it rather than lose either value.
            if status == errSecDuplicateItem {
                log.warning("Another writer added an item under \(redacted: key) first: updating it instead")
                status = update(query, with: attributes, key: key)
            }
        }
        guard status == errSecSuccess else {
            let failure = Self.error(for: status)
            log.error("Couldn't save the secret under \(redacted: key): \(failure)")
            throw failure
        }
        log.debug("Saved the secret under \(redacted: key)")
    }

    /// Removes the secret saved under `key`. Does nothing when there's none.
    ///
    /// - Throws: ``CoreError/deviceLocked``, ``CoreError/missingEntitlement``, or
    ///   ``CoreError/unexpected(domain:code:)``.
    public func remove(_ key: String) throws {
        do {
            if try delete(itemQuery(for: key)) {
                log.debug("Removed the secret under \(redacted: key)")
            } else {
                log.debug("No secret under \(redacted: key) to remove")
            }
        } catch {
            log.error("Couldn't remove the secret under \(redacted: key): \(error)")
            throw error
        }
    }

    /// Removes every item under the store's service: in its access group or, for a store without one, in every group
    /// the app belongs to. Items that sync go too, from every device they sync to.
    ///
    /// - Throws: ``CoreError/deviceLocked``, ``CoreError/missingEntitlement``, or
    ///   ``CoreError/unexpected(domain:code:)``.
    public func removeAll() throws {
        do {
            if try delete(serviceQuery()) {
                log.info("Removed every secret in the store")
            } else {
                log.info("Removed every secret in the store: there were none")
            }
        } catch {
            log.error("Couldn't remove every secret in the store: \(error)")
            throw error
        }
    }

    /// Updates the item `query` matches, whether it syncs or not, and moves it to sync, or stop, as `attributes` say.
    ///
    /// When the key has two items, one that syncs and one that doesn't, as another writer could leave it, moving one
    /// would make it the other's duplicate: the twin the protection doesn't ask for goes first, as this save replaces
    /// its secret anyway.
    private func update(_ query: [String: Any], with attributes: [String: Any], key: String) -> OSStatus {
        let status = keychain.update(query, with: attributes)
        guard status == errSecDuplicateItem else { return status }
        log.warning(
            "Two items under \(redacted: key), one synced and one not: removing the one the protection doesn't ask for"
        )
        var twin = query
        twin[kSecAttrSynchronizable as String] = !protection.attributes.synchronizable
        let removal = keychain.delete(twin)
        guard removal == errSecSuccess || removal == errSecItemNotFound else { return removal }
        return keychain.update(query, with: attributes)
    }

    /// Deletes the items `query` matches, and returns whether there were any.
    private func delete(_ query: [String: Any]) throws(CoreError) -> Bool {
        let status = keychain.delete(query)
        switch status {
        case errSecSuccess: return true
        case errSecItemNotFound: return false
        default: throw Self.error(for: status)
        }
    }

    /// Every item of this store, whether it syncs or not: a query that doesn't say reaches only the items that don't,
    /// so a store would miss what a synced protection saved, and a change of protection would leave a twin. A save's
    /// attributes say which kind its item is.
    private func serviceQuery() -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            kSecUseDataProtectionKeychain as String: true
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    /// The item saved under `key`.
    private func itemQuery(for key: String) -> [String: Any] {
        var query = serviceQuery()
        query[kSecAttrAccount as String] = key
        return query
    }

    /// What a keychain status means for the caller.
    static func error(for status: OSStatus) -> CoreError {
        switch status {
        case errSecInteractionNotAllowed: .deviceLocked
        case errSecMissingEntitlement: .missingEntitlement
        case errSecDiskFull: .outOfSpace
        default: .unexpected(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}

extension KeychainSecretStore.Protection {
    /// What the keychain keeps for this protection: its accessibility, and whether the item syncs.
    ///
    /// Each case names both, so syncing only ever goes with an accessibility that lets the item leave this device: the
    /// keychain refuses an item that syncs but must stay on this device.
    var attributes: (accessible: CFString, synchronizable: Bool) {
        switch self {
        case .whenUnlocked: (kSecAttrAccessibleWhenUnlocked, false)
        case .whenUnlockedThisDeviceOnly: (kSecAttrAccessibleWhenUnlockedThisDeviceOnly, false)
        case .afterFirstUnlock: (kSecAttrAccessibleAfterFirstUnlock, false)
        case .afterFirstUnlockThisDeviceOnly: (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly, false)
        case .whenPasscodeSetThisDeviceOnly: (kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, false)
        case .whenUnlockedSynced: (kSecAttrAccessibleWhenUnlocked, true)
        case .afterFirstUnlockSynced: (kSecAttrAccessibleAfterFirstUnlock, true)
        }
    }
}

/// The four keychain calls the store makes, so tests can stand in for the keychain: unsigned test runs have none.
protocol KeychainCalls: Sendable {
    /// `SecItemCopyMatching`: the status, and the result when there is one.
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, result: AnyObject?)
    /// `SecItemAdd`.
    func add(_ attributes: [String: Any]) -> OSStatus
    /// `SecItemUpdate`.
    func update(_ query: [String: Any], with attributes: [String: Any]) -> OSStatus
    /// `SecItemDelete`.
    func delete(_ query: [String: Any]) -> OSStatus
}

/// The device's keychain.
struct SystemKeychain: KeychainCalls {
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, result: AnyObject?) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        SecItemAdd(attributes as CFDictionary, nil)
    }

    func update(_ query: [String: Any], with attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}
