import Foundation
import NamusKitCore
import NamusKitIdentity

/// Keeps an app's groups: who's in each and in which role, the signed history of every change, and the keys of each
/// group's epochs; and seals and opens the groups' messages.
///
/// The store never sends anything itself. Creating a group, changing one or receiving a change returns a
/// ``Report`` whose ``Delivery`` values the app delivers over any transport, each to its recipient, whose app passes
/// it to its own store's ``receive(_:)``. Messages work the same way: ``seal(_:in:)`` gives data to send to the
/// group's members however the app reaches them, and ``open(_:)`` reads what arrives.
///
/// ```swift
/// let groups = GroupStore(identity: identity, files: files, secrets: keychain)
/// let report = try await groups.create(named: "Climbing", members: [ada, grace])
/// for delivery in report.deliveries {
///     try await transport.send(delivery.data, to: delivery.recipient)
/// }
/// let message = try await groups.seal(Data("Saturday at ten?".utf8), in: report.state.id)
/// ```
///
/// Every change is a record its author signs, naming the records they'd seen. Every member's store checks each record
/// against the group's rules and applies them in one order it computes the same way as everyone else's, so all of
/// them agree on the group whatever order the records arrived in. Whenever who's in the group changes, the store that
/// made the change rotates the group's key: it makes a new random key, the next epoch's, and seals it to each member,
/// so someone taken out can't read what's sent after, and someone added can't read what was sent before. When a member
/// leaves, the admin who ranks first rotates the key as soon as their store hears of it; until then, ``seal(_:in:)``
/// throws ``GroupsError/keyRotationNeeded``, and any member can rotate it.
///
/// Every call is atomic: none suspends while it works, and each saves a group's history and keys before keeping them,
/// so a failed save changes nothing. A group's history lives in one file of the file store, and its keys in one entry
/// of the secret store. A group whose stored data can't be read, because it's damaged or a newer version wrote it,
/// throws ``GroupsError/malformedStoredData`` or ``GroupsError/unsupportedVersion`` from the calls that read it, and
/// ``unreadableGroups()`` lists it. A group whose history can't be read is also left out of ``groups()`` and
/// ``updates()``, which read no keys; one whose keys can't be read stays in them. While the stores can't be read or
/// written, as when the device is locked, calls rethrow their errors, so the app can try again later. Each method lists
/// only the other errors it throws.
///
/// Use one store for a namespace, in one process. Stores don't coordinate with each other: two that change the same
/// group, such as an app's and its extension's, can overwrite each other's changes. Reading a group, as ``open(_:)``
/// does, also removes its expired keys from the secret store: it loads the stored keys again and saves them without the
/// expired ones, and a key another process saves between the two is lost. So a store in a second process, such as an
/// extension that only opens messages, should pass `removesExpiredKeysWhenReading: false`: its reads then write
/// nothing, and the app's store removes the keys. It sees the app's changes once it makes a new store.
public actor GroupStore {
    let identity: Identity
    let files: any FileStore
    let secrets: any SecretStore
    let namespace: String
    let limits: Limits
    let log: Log
    let now: @Sendable () -> Date
    let removesExpiredKeysWhenReading: Bool

    /// The groups read so far, by identifier, as last loaded or saved. Their key rings are loaded only for the groups
    /// in ``keyRingsLoaded``.
    var cache: [GroupID: HeldGroup] = [:]

    /// The groups whose key rings ``cache`` holds.
    var keyRingsLoaded: Set<GroupID> = []

    /// The continuations of the streams ``updates()`` made.
    var observers: [UUID: AsyncStream<[GroupState]>.Continuation] = [:]

    /// Creates a store.
    ///
    /// - Parameters:
    ///   - identity: Your identity. It signs your changes, messages and deliveries, and opens what's sealed to you.
    ///   - files: Where groups' histories are kept, such as a `DiskFileStore` with data protection: they name each
    ///     group's members.
    ///   - secrets: Where groups' keys are kept, such as the keychain.
    ///   - namespace: The directory of the file store the histories are kept in, and the prefix of the secret store's
    ///     keys, so the store shares both safely with other code: one name of letters, digits, `-` or `_`. `"groups"`
    ///     by default.
    ///   - limits: How many old keys, and waiting changes and keys, the store keeps.
    ///   - log: Where the store notes what it does, under the "groups" category: groups created, changed, joined and
    ///     removed, deliveries taken in or turned away, messages sealed and opened, keys rotated and removed, and
    ///     every failure. Group IDs and members are redacted; names and messages are never written. Nothing by
    ///     default.
    ///   - now: The clock that dates your changes and decides when old keys go.
    ///   - removesExpiredKeysWhenReading: Whether reading a group, as ``open(_:)`` and ``seal(_:in:)`` do, also removes
    ///     its expired keys from the secret store. Pass `false` for a store that only reads, in a second process beside
    ///     the app's store, such as a notification extension: it then still never uses an expired key, but leaves
    ///     removing them to the app's store. `true` by default.
    public init(
        identity: Identity,
        files: any FileStore,
        secrets: any SecretStore,
        namespace: String = "groups",
        limits: Limits = Limits(),
        log: Log = .disabled,
        now: @escaping @Sendable () -> Date = { Date() },
        removesExpiredKeysWhenReading: Bool = true
    ) {
        precondition(Self.isValidNamespace(namespace), "A namespace is one name of letters, digits, - or _")
        self.identity = identity
        self.files = files
        self.secrets = secrets
        self.namespace = namespace
        self.limits = limits
        var log = log
        log.category = "groups"
        self.log = log
        self.now = now
        self.removesExpiredKeysWhenReading = removesExpiredKeysWhenReading
    }

    deinit {
        observers.values.forEach { $0.finish() }
    }

    // MARK: Reading

    /// Every group the store holds, oldest first, including those you've left or were taken out of.
    ///
    /// It reads no keys, so it works while the secret store is locked. A group whose stored data can't be read is
    /// left out: ``unreadableGroups()`` lists those.
    public func groups() throws -> [GroupState] {
        do {
            return try readableGroups()
        } catch {
            log.write("Couldn't list the groups: \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// The groups the store keeps whose history or keys can't be read: damaged, or written by a newer version of this
    /// kit.
    ///
    /// ``groups()`` leaves out those whose history can't be read; it reads no keys, so it lists those whose keys can't
    /// be. Remove one with ``remove(_:)``, or keep it until the app is updated. Since it reads the groups' keys, it
    /// throws the secret store's errors while that can't be read, as when the device is locked.
    public func unreadableGroups() throws -> [GroupID] {
        do {
            return try groupIDs().filter { try readableHistory(of: $0) == nil || !hasReadableKeys($0) }
        } catch {
            log.write("Couldn't list the unreadable groups: \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Every change in effect in a group, in the order they apply: the lines a conversation shows, rebuilt.
    ///
    /// - Throws: ``GroupsError/groupNotFound`` if the store holds no such group.
    public func changes(in id: GroupID) throws -> [Change] {
        do {
            guard let group = try history(of: id) else { throw GroupsError.groupNotFound }
            return group.fold.applied.compactMap { group.history[$0]?.change }
        } catch {
            log.write("Couldn't list the changes in group \(redacted: id): \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// The group with `id`, or nil when the store holds none. It reads no keys.
    public func load(_ id: GroupID) throws -> GroupState? {
        do {
            return try history(of: id)?.state
        } catch {
            log.write("Couldn't load group \(redacted: id): \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// The store's groups now, and again after every change, for as long as the stream is iterated.
    ///
    /// The stream holds only the newest list a slow reader hasn't taken yet. A group whose stored data can't be read is
    /// left out, as from ``groups()``. It finishes when the store goes.
    public func updates() throws -> AsyncStream<[GroupState]> {
        do {
            let groups = try readableGroups()
            let (stream, continuation) = AsyncStream.makeStream(
                of: [GroupState].self,
                bufferingPolicy: .bufferingNewest(1)
            )
            let id = UUID()
            observers[id] = continuation
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                Task { await self.removeObserver(id) }
            }
            continuation.yield(groups)
            log.debug("Started a stream of updates: \(observers.count) open")
            return stream
        } catch {
            log.write("Couldn't start a stream of updates: \(error)", at: Self.level(of: error))
            throw error
        }
    }

    // MARK: Changing

    /// Creates a group with you as its admin, and seals its first key to every member.
    ///
    /// Deliver the report's deliveries: each carries the group's history and key to one member. Each member's store
    /// holds the creation as an invitation until they accept it. The creation names every member, so it grows with
    /// them, 66 bytes each, and goes to each of them: a group of 1,000 makes 999 deliveries of about 66 KB.
    ///
    /// - Parameters:
    ///   - name: The group's name; it's cleaned, and may be empty.
    ///   - members: The others to start with, as members. Your own identity and repeats are left out; promote admins
    ///     afterwards.
    /// - Throws: ``GroupsError/groupFull`` for more than ``GroupState/maximumMemberCount`` members with you, and
    ///   ``GroupsError/alreadyAMember`` when two of them share a signing key.
    public func create(named name: String, members: [PublicIdentity]) throws -> Report {
        do {
            var seen: Set<Fingerprint> = [identity.fingerprint]
            let others = members.filter { seen.insert($0.fingerprint).inserted }.map { Member(identity: $0) }
            let initial = [Member(identity: identity.publicIdentity, role: .admin)] + others
            guard initial.count <= GroupState.maximumMemberCount else { throw GroupsError.groupFull }
            let body = Record.Body.create(nonce: Self.randomNonce(), name: GroupName.clean(name), members: initial)
            try Roster().check(body, by: identity.fingerprint)
            let creation = try RecordFormat.make(
                body,
                in: nil,
                parents: [],
                milliseconds: currentMilliseconds(),
                signedBy: identity
            )
            var group = HeldGroup(history: try History(genesis: creation))
            let rotation = try rotateKey(in: &group)
            let deliveries = try deliveries(of: [creation, rotation], in: &group, before: [])
            try save(group, isNew: true)
            log.info("Created group \(redacted: group.id) with \(initial.count) members")
            return Report(
                state: group.state,
                changes: [creation, rotation].compactMap(\.change),
                deliveries: deliveries,
                isMissingChanges: false
            )
        } catch {
            log.write("Couldn't create a group: \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Makes a change to a group: signs it, applies it, and rotates the group's key when it changes who's in the
    /// group.
    ///
    /// Deliver the report's deliveries. Members get the change, and the new key when there is one; someone added gets
    /// the group's whole history; someone taken out gets the change, so their store knows, and never the new key.
    ///
    /// - Parameters:
    ///   - edit: The change.
    ///   - id: The group.
    /// - Throws: ``GroupsError/groupNotFound`` if the store holds no such group; ``GroupsError/notAMember`` if you're
    ///   not in it; ``GroupsError/notAllowed`` if your role doesn't allow the change; for the member it names,
    ///   ``GroupsError/alreadyAMember``, ``GroupsError/memberNotFound``, ``GroupsError/roleUnchanged``,
    ///   ``GroupsError/lastAdmin`` or ``GroupsError/groupFull``, which ``GroupState/allows(_:by:)`` tells beforehand;
    ///   and ``GroupsError/unsupportedVersion`` while the group's history holds a critical change a newer version
    ///   made, for every change but ``Change/Edit/leave``.
    public func apply(_ edit: Change.Edit, to id: GroupID) throws -> Report {
        do {
            guard var group = try held(id) else { throw GroupsError.groupNotFound }
            let body = Record.Body(edit)
            try group.fold.roster.check(body, by: identity.fingerprint)
            // A critical change a newer version made may have changed who's in the group, so this version makes no
            // change that rotates the key or goes to the members; leaving takes only you out, and needs no key.
            guard !group.fold.requiresNewerVersion || edit == .leave else { throw GroupsError.unsupportedVersion }
            let membersBefore = group.fold.roster.memberIDs
            var made: [Record] = []
            if case .rotateKey = edit {
                made.append(try rotateKey(in: &group))
            } else {
                let record = try append(body, to: &group)
                // It follows every record the store has, so it applies last, exactly as checked.
                guard group.fold.appliedIDs.contains(record.id) else { throw GroupsError.notAllowed }
                made.append(record)
                let membersAfter = group.fold.roster.memberIDs
                if membersAfter != membersBefore, membersAfter.contains(identity.fingerprint) {
                    made.append(try rotateKey(in: &group))
                }
            }
            let deliveries = try deliveries(of: made, in: &group, before: membersBefore)
            try save(group)
            log.info("Changed group \(redacted: id): \(public: body.name)")
            return Report(
                state: group.state,
                changes: made.compactMap(\.change),
                deliveries: deliveries,
                isMissingChanges: !group.history.pending.isEmpty
            )
        } catch {
            let kind = Record.Body(edit).name
            log.write("Couldn't change group \(redacted: id), \(public: kind): \(error)", at: Self.level(of: error))
            throw error
        }
    }

    // MARK: Removing

    /// Forgets a group on this device: its history and its keys.
    ///
    /// It tells nobody. To leave the group, apply ``Change/Edit/leave`` and deliver what it returns first. If a member
    /// sends the group's history again, ``receive(_:)`` reports it as an invitation.
    public func remove(_ id: GroupID) throws {
        do {
            try secrets.remove(secretKey(for: id))
            try files.remove(path(for: id))
            cache[id] = nil
            keyRingsLoaded.remove(id)
            publish()
            log.info("Removed group \(redacted: id)")
        } catch {
            log.write("Couldn't remove group \(redacted: id): \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Drops the keys of every group's earlier epochs that ``Limits`` no longer keeps, from memory and from the
    /// secret store.
    ///
    /// Every call that reads a group drops its expired keys, but a group nobody reads keeps them until it's read. Run
    /// this from time to time, for example from a background task, so old keys don't outlive their lifetime.
    public func removeExpiredKeys() throws {
        do {
            let ids = try groupIDs()
            for id in ids {
                do {
                    _ = try held(id, savingKeys: .always)
                } catch GroupsError.malformedStoredData, GroupsError.unsupportedVersion {
                    log.warning("Skipped group \(redacted: id) for expired keys: its stored data can't be read")
                    continue
                }
            }
            log.info("Removed the expired keys of \(ids.count) group(s)")
        } catch {
            log.write("Couldn't remove the expired keys: \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Forgets every group on this device: every history and every key.
    ///
    /// It's what an app's data wipe runs for this store. If it fails part way, calling it again finishes the job.
    public func removeAll() throws {
        do {
            for id in try groupIDs() {
                try secrets.remove(secretKey(for: id))
            }
            try files.remove(namespace)
            cache.removeAll()
            keyRingsLoaded.removeAll()
            publish()
            log.info("Removed every group")
        } catch {
            log.write("Couldn't remove every group: \(error)", at: Self.level(of: error))
            throw error
        }
    }

    /// Adds a step to `registry` that runs ``removeAll()`` when the app wipes its data.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("groups:\(namespace)") { try await self.removeAll() })
    }
}
