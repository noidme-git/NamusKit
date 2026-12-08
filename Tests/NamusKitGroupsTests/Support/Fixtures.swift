import Foundation
import NamusKitCore
@testable import NamusKitGroups
import NamusKitIdentity
import NamusKitWire
import Synchronization
import Testing

/// A clock tests set and move by hand.
final class TestClock: Sendable {
    private let current: Mutex<Date>

    /// A clock at `start`: 15 January 2027 by default, a whole second.
    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        current = Mutex(start)
    }

    /// The time now.
    var now: Date {
        current.withLock { $0 }
    }

    /// Moves the clock on by `seconds`.
    func advance(by seconds: TimeInterval) {
        current.withLock { $0 += seconds }
    }

    /// The clock as a store reads it.
    var reading: @Sendable () -> Date {
        { self.now }
    }
}

/// One person's device: an identity, and a group store over in-memory stores on a shared clock.
struct Device {
    let identity: Identity
    let files: InMemoryFileStore
    let secrets: InMemorySecretStore
    let clock: TestClock
    let limits: GroupStore.Limits
    let log: Log
    let store: GroupStore

    /// A new device with a new identity.
    init(
        clock: TestClock,
        limits: GroupStore.Limits = GroupStore.Limits(),
        log: Log = .disabled
    ) {
        self.init(
            identity: Identity(),
            files: InMemoryFileStore(),
            secrets: InMemorySecretStore(),
            clock: clock,
            limits: limits,
            log: log
        )
    }

    private init(
        identity: Identity,
        files: InMemoryFileStore,
        secrets: InMemorySecretStore,
        clock: TestClock,
        limits: GroupStore.Limits,
        log: Log
    ) {
        self.identity = identity
        self.files = files
        self.secrets = secrets
        self.clock = clock
        self.limits = limits
        self.log = log
        store = GroupStore(
            identity: identity,
            files: files,
            secrets: secrets,
            limits: limits,
            log: log,
            now: clock.reading
        )
    }

    /// The same identity and stores in a new group store, as after the app starts again.
    func restarted() -> Device {
        Device(
            identity: identity,
            files: files,
            secrets: secrets,
            clock: clock,
            limits: limits,
            log: log
        )
    }

    /// The device's fingerprint, as members know it.
    var id: Fingerprint {
        identity.fingerprint
    }

    /// The device's public identity.
    var publicIdentity: PublicIdentity {
        identity.publicIdentity
    }
}

/// Delivers each of `report`'s deliveries to the device it's for, accepting any invitation, and returns what each
/// device's store reported.
@discardableResult
func deliver(_ report: GroupStore.Report, to devices: [Device]) async throws -> [Fingerprint: GroupStore.Report] {
    var reports: [Fingerprint: GroupStore.Report] = [:]
    for delivery in report.deliveries {
        guard let device = devices.first(where: { $0.id == delivery.recipient.fingerprint }) else { continue }
        reports[device.id] = try await device.receiveAccepting(delivery.data)
    }
    return reports
}

extension Device {
    /// Receives `data`, and accepts it when it's an invitation.
    @discardableResult
    func receiveAccepting(_ data: Data) async throws -> GroupStore.Report {
        let report = try await store.receive(data)
        guard let invitation = report.invitation else { return report }
        return try await store.accept(invitation)
    }
}

/// Delivers `report`'s deliveries, then those of every report they lead to, until nothing is left to deliver.
func deliverAll(_ report: GroupStore.Report, to devices: [Device]) async throws {
    var waiting = [report]
    while let next = waiting.popLast() {
        let reports = try await deliver(next, to: devices)
        waiting.append(contentsOf: reports.values.filter { !$0.deliveries.isEmpty })
    }
}

/// The delivery in `report` for `device`.
func delivery(in report: GroupStore.Report, for device: Device) throws -> Delivery {
    try #require(report.deliveries.first { $0.recipient.fingerprint == device.id })
}

/// Records made by hand, for tests of the history and the rules below the store.
enum Records {
    /// A creation by `creator` with `others` as members.
    static func creation(
        by creator: Identity,
        name: String = "Climbing",
        others: [Member] = [],
        milliseconds: Int64 = 1_000
    ) throws -> Record {
        let members = [Member(identity: creator.publicIdentity, role: .admin)] + others
        return try RecordFormat.make(
            .create(nonce: Data(repeating: 7, count: RecordFormat.nonceByteCount), name: name, members: members),
            in: nil,
            parents: [],
            milliseconds: milliseconds,
            signedBy: creator
        )
    }

    /// A record of `body` by `author` that follows `parents`.
    static func make(
        _ body: Record.Body,
        by author: Identity,
        after parents: [Record],
        at milliseconds: Int64
    ) throws -> Record {
        let groupID = try #require(parents.first?.groupID)
        return try RecordFormat.make(
            body,
            in: groupID,
            parents: parents.map(\.id),
            milliseconds: milliseconds,
            signedBy: author
        )
    }

    /// A rotation by `author` after `parents`, at the epoch its place gives, committing to `key`.
    static func rotation(
        by author: Identity,
        after parents: [Record],
        epoch: UInt64,
        key: SecretKey = SecretKey(),
        at milliseconds: Int64
    ) throws -> Record {
        let groupID = try #require(parents.first?.groupID)
        let commitment = KeyCommitment.make(to: key, groupID: groupID, epoch: epoch)
        return try make(.rotateKey(epoch: epoch, commitment: commitment), by: author, after: parents, at: milliseconds)
    }

    /// The bytes of a record whose fields are exactly `fields`, signed by `author`: for records this kit never makes.
    static func signedBytes(_ fields: [TLVRecord], by author: Identity, version: UInt8 = RecordFormat.version) throws
        -> Data {
        let encodedFields = try RecordFormat.fieldFormat.encode(fields)
        var signed = RecordFormat.signatureLabel
        signed.append(version)
        signed.append(encodedFields)
        let signature = try author.signingKey.signature(for: signed)
        return Data([version]) + signature.rawRepresentation + encodedFields
    }
}

/// The history that starts with `records[0]` and holds the rest.
func history(of records: [Record]) throws -> History {
    var history = try History(genesis: try #require(records.first))
    history.insert(records.dropFirst(), waitingLimit: .generous)
    return history
}

/// What `records` add up to.
func fold(of records: [Record]) throws -> Fold {
    Fold(try history(of: records))
}

/// A member with a new identity, in `role`.
func newMember(_ role: Role = .member) -> (identity: Identity, member: Member) {
    let identity = Identity()
    return (identity, Member(identity: identity.publicIdentity, role: role))
}

extension WaitingLimit {
    /// Room for every record a test makes.
    static let generous = WaitingLimit(count: 1_000, byteCount: 100_000_000)

    /// Room for `count` records of any size.
    static func records(_ count: Int) -> WaitingLimit {
        WaitingLimit(count: count, byteCount: 100_000_000)
    }
}

/// A secret store that can be made unavailable, as the keychain is while the device is locked.
final class SwitchableSecretStore: SecretStore {
    /// The error it throws while unavailable.
    struct Unavailable: Error {}

    private let values = Mutex<[String: Data]>([:])
    private let available = Mutex(true)

    /// Whether reads and writes work.
    var isAvailable: Bool {
        get { available.withLock { $0 } }
        set { available.withLock { $0 = newValue } }
    }

    func load(_ key: String) throws -> Data? {
        guard isAvailable else { throw Unavailable() }
        return values.withLock { $0[key] }
    }

    func save(_ data: Data, to key: String) throws {
        guard isAvailable else { throw Unavailable() }
        values.withLock { $0[key] = data }
    }

    func remove(_ key: String) throws {
        guard isAvailable else { throw Unavailable() }
        values.withLock { $0[key] = nil }
    }
}
