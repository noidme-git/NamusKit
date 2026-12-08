import Foundation
import Security
import Synchronization
@testable import NamusKitCore

/// Stands in for the keychain: keeps generic-password items in memory, answers with the statuses the `SecItem`
/// functions give, records what every call asked for, and fails on demand. Tests never touch the real keychain.
final class FakeKeychain: KeychainCalls {
    enum Call: Sendable, Equatable {
        case copyMatching, add, update, delete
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
        var value: Data?
    }

    /// An item as the keychain keeps it.
    struct Item: Sendable, Equatable {
        var data: Data
        var accessible: String?
    }

    private struct ItemKey: Hashable {
        var service: String
        var accessGroup: String?
        var account: String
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
    func insert(_ data: Data, service: String, accessGroup: String? = nil, account: String, accessible: String? = nil) {
        let key = ItemKey(service: service, accessGroup: accessGroup, account: account)
        state.withLock { $0.items[key] = Item(data: data, accessible: accessible) }
    }

    /// The item saved under `account`, or nil.
    func item(service: String, accessGroup: String? = nil, account: String) -> Item? {
        let key = ItemKey(service: service, accessGroup: accessGroup, account: account)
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
            guard let key = Self.itemKey(for: request), let item = state.items[key] else {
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
            guard let key = Self.itemKey(for: request), let data = request.value else { return errSecParam }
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
        return state.withLock { state in
            state.requests.append(request)
            if let status = state.takeFailure(for: .update) { return status }
            guard let key = Self.itemKey(for: request), var item = state.items[key] else { return errSecItemNotFound }
            if let data = request.value {
                item.data = data
            }
            if let accessible = request.accessible {
                item.accessible = accessible
            }
            state.items[key] = item
            return errSecSuccess
        }
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        let request = Self.request(.delete, query)
        return state.withLock { state in
            state.requests.append(request)
            if let status = state.takeFailure(for: .delete) { return status }
            let matching = state.items.keys.filter { key in
                key.service == request.service
                    && key.accessGroup == request.accessGroup
                    && (request.account == nil || key.account == request.account)
            }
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
            value: dictionary[kSecValueData as String] as? Data
        )
    }

    private static func itemKey(for request: Request) -> ItemKey? {
        guard let service = request.service, let account = request.account else { return nil }
        return ItemKey(service: service, accessGroup: request.accessGroup, account: account)
    }
}
