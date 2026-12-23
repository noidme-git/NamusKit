import Foundation
import Security
import Synchronization
@testable import NamusKitCore

/// Stands in for the keychain: keeps generic-password items in memory, answers with the statuses the `SecItem`
/// functions give, records what every call asked for, and fails on demand. Tests never touch the real keychain.
///
/// Access groups work as `SecItem.h` describes: an add that names no group puts the item in the app's default group,
/// and a read, update or delete that names none reaches the matching items in every group. So does syncing: an item
/// that syncs and one that doesn't are two items, even under one account. A call that doesn't say which it means
/// reaches only the one that doesn't sync, and one that asks with `kSecAttrSynchronizableAny` reaches both. That value
/// only searches: an add, or an update's new attributes, that holds it is refused with `errSecParam`.
final class FakeKeychain: KeychainCalls {
    /// The group an add that names none puts its item in, as the app's default access group.
    static let defaultAccessGroup = "TEAMID.com.example.app"

    enum Call: Sendable, Equatable {
        case copyMatching, add, update, delete
    }

    /// What a call's `kSecAttrSynchronizable` says: that the item syncs, that it doesn't, or, in a search,
    /// `kSecAttrSynchronizableAny`, either.
    enum Syncing: Sendable, Equatable {
        case synced, notSynced, either
    }

    /// What a call asked for, read from the query and attributes it passed.
    struct Request: Sendable, Equatable {
        var call: Call
        var itemClass: String?
        var service: String?
        var account: String?
        var accessGroup: String?
        var usesDataProtectionKeychain: Bool?
        var returnsData: Bool?
        var matchLimit: String?
        var accessible: String?
        var synchronizable: Syncing?
        var value: Data?
    }

    /// An item as the keychain keeps it.
    struct Item: Sendable, Equatable {
        var data: Data
        var accessible: String?
    }

    private struct ItemKey: Hashable {
        var service: String
        var accessGroup: String
        var account: String
        var synchronizable: Bool
    }

    private struct State {
        var items: [ItemKey: Item] = [:]
        var requests: [Request] = []
        var failures: [Call: [OSStatus]] = [:]
        var racingWriterItem: Item?
        var readsSomethingOtherThanData = false

        mutating func takeFailure(for call: Call) -> OSStatus? {
            guard var statuses = failures[call], !statuses.isEmpty else { return nil }
            let status = statuses.removeFirst()
            failures[call] = statuses
            return status
        }
    }

    private let state = Mutex(State())

    /// What a read finds.
    private enum ReadAnswer {
        case status(OSStatus)
        case data(Data)
        case somethingOtherThanData
    }

    // MARK: - Controls

    /// Every call so far, oldest first.
    var requests: [Request] {
        state.withLock { $0.requests }
    }

    /// The calls so far, oldest first.
    var calls: [Call] {
        requests.map(\.call)
    }

    /// Makes the next call of this kind answer `status` and do nothing.
    func fail(_ call: Call, with status: OSStatus) {
        state.withLock { $0.failures[call, default: []].append(status) }
    }

    /// Makes another writer save `data` just before the next add, as if it won a race to create the item.
    func letAnotherWriterAddFirst(_ data: Data) {
        state.withLock { $0.racingWriterItem = Item(data: data, accessible: nil) }
    }

    /// Makes the next successful read return a string instead of data.
    func readSomethingOtherThanDataNext() {
        state.withLock { $0.readsSomethingOtherThanData = true }
    }

    /// Puts an item in place, as an earlier save would have.
    func insert(
        _ data: Data,
        service: String,
        accessGroup: String = FakeKeychain.defaultAccessGroup,
        account: String,
        accessible: String? = nil,
        synchronizable: Bool = false
    ) {
        let key = ItemKey(service: service, accessGroup: accessGroup, account: account, synchronizable: synchronizable)
        state.withLock { $0.items[key] = Item(data: data, accessible: accessible) }
    }

    /// The item saved under `account` in `accessGroup` that syncs, or doesn't, as `synchronizable` says; or nil.
    func item(
        service: String,
        accessGroup: String = FakeKeychain.defaultAccessGroup,
        account: String,
        synchronizable: Bool = false
    ) -> Item? {
        let key = ItemKey(service: service, accessGroup: accessGroup, account: account, synchronizable: synchronizable)
        return state.withLock { $0.items[key] }
    }

    // MARK: - KeychainCalls

    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, result: AnyObject?) {
        let request = Self.request(.copyMatching, query)
        let answer = state.withLock { state -> ReadAnswer in
            state.requests.append(request)
            if let status = state.takeFailure(for: .copyMatching) { return .status(status) }
            if state.readsSomethingOtherThanData {
                state.readsSomethingOtherThanData = false
                return .somethingOtherThanData
            }
            guard let item = state.items.first(where: { Self.matches($0.key, request) })?.value else {
                return .status(errSecItemNotFound)
            }
            return .data(item.data)
        }
        switch answer {
        case .status(let status): return (status, nil)
        case .data(let data): return (errSecSuccess, data as NSData)
        case .somethingOtherThanData: return (errSecSuccess, "not data" as NSString)
        }
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        let request = Self.request(.add, attributes)
        return state.withLock { state in
            state.requests.append(request)
            if let status = state.takeFailure(for: .add) { return status }
            guard let service = request.service, let account = request.account, let data = request.value,
                  request.synchronizable != .either else {
                return errSecParam
            }
            let group = request.accessGroup ?? Self.defaultAccessGroup
            let key = ItemKey(
                service: service,
                accessGroup: group,
                account: account,
                synchronizable: request.synchronizable == .synced
            )
            if let racingItem = state.racingWriterItem {
                state.racingWriterItem = nil
                state.items[key] = racingItem
            }
            guard state.items[key] == nil else { return errSecDuplicateItem }
            state.items[key] = Item(data: data, accessible: request.accessible)
            return errSecSuccess
        }
    }

    func update(_ query: [String: Any], with attributes: [String: Any]) -> OSStatus {
        // `SecItemUpdate` rejects a query that asks for results.
        guard query[kSecReturnData as String] == nil, query[kSecMatchLimit as String] == nil else { return errSecParam }
        let request = Self.request(.update, query.merging(attributes) { _, new in new })
        // The query picks the items; the attributes change them.
        let search = Self.request(.update, query)
        let change = Self.request(.update, attributes)
        guard change.synchronizable != .either else { return errSecParam }
        return state.withLock { state in
            state.requests.append(request)
            if let status = state.takeFailure(for: .update) { return status }
            // `SecItemUpdate` changes every item the query matches.
            let matching = state.items.keys.filter { Self.matches($0, search) }
            guard !matching.isEmpty else { return errSecItemNotFound }
            var changed: [ItemKey: Item] = [:]
            for key in matching {
                guard var item = state.items[key] else { continue }
                item.data = change.value ?? item.data
                item.accessible = change.accessible ?? item.accessible
                var changedKey = key
                changedKey.synchronizable = change.synchronizable.map { $0 == .synced } ?? key.synchronizable
                // An item made to sync, or to stop syncing, can't take the place of its twin.
                if changedKey != key, state.items[changedKey] != nil { return errSecDuplicateItem }
                changed[changedKey] = item
            }
            for key in matching {
                state.items[key] = nil
            }
            state.items.merge(changed) { _, new in new }
            return errSecSuccess
        }
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        let request = Self.request(.delete, query)
        return state.withLock { state in
            state.requests.append(request)
            if let status = state.takeFailure(for: .delete) { return status }
            let matching = state.items.keys.filter { Self.matches($0, request) }
            guard !matching.isEmpty else { return errSecItemNotFound }
            for key in matching {
                state.items[key] = nil
            }
            return errSecSuccess
        }
    }

    // MARK: - Reading queries

    private static func request(_ call: Call, _ dictionary: [String: Any]) -> Request {
        Request(
            call: call,
            itemClass: dictionary[kSecClass as String] as? String,
            service: dictionary[kSecAttrService as String] as? String,
            account: dictionary[kSecAttrAccount as String] as? String,
            accessGroup: dictionary[kSecAttrAccessGroup as String] as? String,
            usesDataProtectionKeychain: dictionary[kSecUseDataProtectionKeychain as String] as? Bool,
            returnsData: dictionary[kSecReturnData as String] as? Bool,
            matchLimit: dictionary[kSecMatchLimit as String] as? String,
            accessible: dictionary[kSecAttrAccessible as String] as? String,
            synchronizable: syncing(dictionary[kSecAttrSynchronizable as String]),
            value: dictionary[kSecValueData as String] as? Data
        )
    }

    /// What a call's `kSecAttrSynchronizable` value says, or nil when it has none, or one the keychain doesn't take.
    private static func syncing(_ value: Any?) -> Syncing? {
        if let synced = value as? Bool { return synced ? .synced : .notSynced }
        if let value = value as? String, value == kSecAttrSynchronizableAny as String { return .either }
        return nil
    }

    /// Whether a query reaches an item: the same service, the query's group or any group when it names none, the
    /// query's account or any account when it names none, and an item that syncs only when the query asks for one or
    /// for either kind.
    private static func matches(_ key: ItemKey, _ request: Request) -> Bool {
        let syncing = switch request.synchronizable {
        case .either: true
        case .synced: key.synchronizable
        case .notSynced, nil: !key.synchronizable
        }
        return key.service == request.service
            && (request.accessGroup == nil || key.accessGroup == request.accessGroup)
            && (request.account == nil || key.account == request.account)
            && syncing
    }
}
