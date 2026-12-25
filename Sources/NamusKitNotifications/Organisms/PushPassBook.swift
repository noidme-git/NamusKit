import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitWire

/// Makes the push passes a device gives the people it lets reach it, makes them again before they lapse, and keeps the
/// lines that revoke them on the app's push relay.
///
/// A pass lets its holder have the relay wake this device: it carries the device's push tokens, sealed to the relay's
/// key, so the holder never sees them. Give each person a ``PassAudience`` of their own, and ask the book for their
/// pass. It makes one the first time and gives the same one after, until it's due to be made again:
///
/// ```swift
/// let passes = PushPassBook(
///     client: relay,
///     installKeys: KeyRing(secrets: keychain, namespace: "push-install"),
///     store: settings,
///     log: log
/// )
///
/// // The device's tokens, from each of its two push registrations' uploads:
/// send(await passes.tokensChanged(alert: alertToken, voip: voipToken))
///
/// // A person who may reach this device:
/// let pass = try await passes.pass(for: person.audience, classes: [.call, .message])
///
/// // One who no longer may:
/// await passes.revoke(person.audience)
///
/// // When the app opens, and each time `relay.sealingKeyUpdates()` gives a key:
/// send(await passes.renewDue())
/// ```
///
/// A pass is made again, and given back to be sent to its holder, when it's older than the policy's
/// ``PassPolicy/renewAfter`` and the part of ``PassPolicy/renewJitter`` its audience waits, when it's past its soft
/// end, when the relay has moved to another key, and when the device's tokens change.
///
/// Revoking an audience asks the relay to deny every pass made for it, the ones its holder already has included: a
/// line, signed with the install key and named by a key only passes for that audience lead to. Lines go in requests
/// of at most ``PassPolicy/linesPerRequest``, ``PassPolicy/requestSpacing`` apart, and go again before the relay would
/// drop them and whenever it has started afresh, which the book asks when the relay hasn't answered it for
/// ``PassPolicy/freshStartCheckInterval``, until every pass made before the revoke is older than
/// ``PassPolicy/passLife``. One the relay didn't take waits for the next request.
///
/// The book dates passes and times lines by the relay's clock, as its client learns it from the relay's answers, which
/// the book asks for each ``PassPolicy/freshStartCheckInterval`` while it holds passes, so a device whose clock is
/// wrong still makes passes the relay takes. A pass dated more than a day ahead of that clock is made again.
///
/// Passes and lines are bound to the labels of the client's ``PushRelayConfiguration``, so the book can't seal for one
/// relay and send to another.
///
/// The install key is the book's own, kept in `installKeys` under the name `"install"`: its public half is in every
/// pass, and it signs the install's lines. Give the book a ring of its own.
public actor PushPassBook {
    /// The name the install key is kept under in its ring.
    static let installKeyName = "install"
    /// The relay's operation that sets an install's lines.
    static let linesOperation = "set"
    /// The relay's operation that asks nothing, answered with its state's generation.
    static let freshStartOperation = "hello"
    /// How far ahead of the relay's clock, in seconds, a pass may be dated before it's due: one dated further was made
    /// by a clock that has since been corrected, and the relay refuses it until its own clock catches up.
    static let madeAheadLimit: Int64 = 86_400

    let client: PushRelayClient
    let installKeys: KeyRing<SigningKey>
    let store: any KeyValueStore
    let storeKey: String
    let layout: PushPassLayout
    let lineRequest: PushLineRequest
    let policy: PassPolicy
    let stopwatch: Stopwatch
    let log: Log
    /// The install key, once read or made.
    var installKey: SigningKey?
    /// Whether a data wipe has erased what the book saved, after which it saves, makes and sends nothing.
    var isErased = false
    /// The book as saved; nil until it's read, once, at the first call that needs it.
    var saved: State?
    /// Whether lines are being sent: a call meanwhile leaves its lines to that send, and waits for it to end.
    let lineSending = StateBroadcast(false)
    /// The stopwatch's reading before which no request of lines goes.
    var nextRequestReading: Duration = .zero

    /// Creates a pass book.
    ///
    /// - Parameters:
    ///   - client: The app's push relay client, which lines are sent with, whose key passes are sealed to and whose
    ///     configuration's labels passes and lines are bound to.
    ///   - installKeys: A ring of the book's own, where it keeps the install key under the name `"install"`.
    ///   - store: Where the book saves its passes, its lines and the device's tokens: give it a store only the app can
    ///     read. Its data wipe step erases them; the book then saves, makes and sends nothing, but the step, run again,
    ///     still erases what `storeKey` holds: give the next book a new wipe, as ``register(into:timeLimit:)`` says.
    ///   - storeKey: The key they're saved under.
    ///   - policy: How passes and lines are timed.
    ///   - clock: The clock the requests of lines are spaced on.
    ///   - log: Where the book notes what it does, under the "notifications.push-passes" category: passes made, given
    ///     and renewed, and lines sent, as counts and outcomes, never tokens, audiences, passes or keys.
    /// - Precondition: The policy's ``PassPolicy/linesPerRequest`` is between 1 and 255, its durations are positive,
    ///   and its ``PassPolicy/lineLife`` is longer than its ``PassPolicy/resendBeforeLapse``.
    public init(
        client: PushRelayClient,
        installKeys: KeyRing<SigningKey>,
        store: any KeyValueStore,
        storeKey: String = "notifications.push-passes",
        policy: PassPolicy = PassPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        precondition((1...255).contains(policy.linesPerRequest), "A request carries from 1 to 255 lines.")
        precondition(
            [
                policy.softLife, policy.passLife, policy.renewAfter, policy.lineLife, policy.resendBeforeLapse,
                policy.freshStartCheckInterval
            ].allSatisfy { $0 > .zero }
                && policy.renewJitter >= .zero && policy.requestSpacing >= .zero,
            "A pass policy's durations are positive."
        )
        precondition(policy.lineLife > policy.resendBeforeLapse, "A line lives longer than it's resent before lapsing.")
        var log = log
        log.category = "notifications.push-passes"
        self.client = client
        self.installKeys = installKeys
        self.store = store
        self.storeKey = storeKey
        layout = PushPassLayout(label: client.configuration.labels.pass)
        lineRequest = PushLineRequest(label: client.configuration.labels.lines)
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.log = log
    }

    // MARK: Passes

    /// The pass for `audience` allowing `classes`: the one made before while it isn't due to be made again, or a new
    /// one, kept for next time.
    ///
    /// - Parameters:
    ///   - audience: Whom the pass is for.
    ///   - classes: The classes of push it allows. A pass made before for other classes is made again.
    /// - Returns: The pass, to give to the audience's holder.
    /// - Throws: ``NotificationError/noPushToken`` before the device has a token a pass can carry,
    ///   ``NotificationError/installKeyUnavailable`` when the install key can't be read or made now,
    ///   ``NotificationError/audienceRevoked`` for an audience revoked before, ``NotificationError/withdrawn`` once the
    ///   book has begun leaving the relay in a data wipe, in this launch or in one before whose wipe hasn't erased the
    ///   book yet, and ``NotificationError/sealingFailed`` if the pass can't be sealed.
    public func pass(for audience: PassAudience, classes: PushClasses) async throws(NotificationError) -> PushPass {
        // Checked before the key is read, so leaving the relay makes no key, and again after, so a call that waited for
        // the key while a withdrawal began makes nothing either.
        try refuseWhileWithdrawing()
        let key = try await loadOrCreateInstallKey()
        try refuseWhileWithdrawing()
        var state = currentState()
        guard state.lines[audience]?.isRevoked != true else {
            log.warning("Refused a pass for a revoked audience")
            throw .audienceRevoked
        }
        let time = relayNow
        if let given = state.given[audience], given.pass.classes == classes,
           !isDue(given, of: audience, in: state, at: time) {
            log.debug("Gave the pass made before")
            return given.pass
        }
        let pass: PushPass
        do {
            pass = try make(for: audience, classes: classes, with: key, in: &state, at: time)
        } catch {
            log.warning("Couldn't make a pass: \(error)")
            throw error
        }
        save(state)
        log.info("Made a pass")
        return pass
    }

    /// Sends the lines that wait or that the relay would soon drop, and asks the relay whether it has started afresh
    /// when it hasn't answered for the policy's ``PassPolicy/freshStartCheckInterval`` while the book holds passes or
    /// lines. Then it makes again every pass that's due by the relay's clock, and gives those to send to their holders.
    ///
    /// Call it when the app opens, and each time the client's `sealingKeyUpdates()` gives a key: every pass sealed to
    /// another key is due.
    ///
    /// - Returns: The passes made again, by audience. A pass that couldn't be made again, as before the device has a
    ///   token, stays due and is made at a later call.
    public func renewDue() async -> [PassAudience: PushPass] {
        await sendLines()
        await checkForFreshStart()
        return await renewPasses()
    }

    /// Takes the device's push tokens, and makes every pass again when they changed.
    ///
    /// Call it from the uploads of the app's push registrations, one for each kind of token, with both tokens each
    /// time: ``PushRegistration`` decides when a token has changed, and the book follows it.
    ///
    /// - Parameters:
    ///   - alert: The device's alert token, as lowercase hex; nil for none.
    ///   - voip: The device's VoIP token, as lowercase hex; nil for none.
    /// - Returns: The passes made again, by audience, to send again to their holders. A token that isn't hex, or is
    ///   longer than a pass carries, counts as none. Once the book has begun leaving the relay in a data wipe, it keeps
    ///   no token and makes nothing.
    public func tokensChanged(alert: String?, voip: String?) async -> [PassAudience: PushPass] {
        guard !isWithdrawing else {
            log.debug("Kept no push tokens: the book is leaving the push relay")
            return [:]
        }
        let alertToken = token(alert)
        let voipToken = token(voip)
        var state = currentState()
        if state.alertToken != alertToken || state.voipToken != voipToken {
            state.alertToken = alertToken
            state.voipToken = voipToken
            state.tokenEpoch += 1
            save(state)
            log.info("The device's push tokens changed: every pass is due")
        } else {
            log.debug("The device's push tokens are the ones its passes carry")
        }
        return await renewPasses()
    }

    // MARK: Revoking

    /// Revokes every pass made for `audience`, the ones its holder already has included, and sends the line that
    /// denies them.
    ///
    /// The audience is never given a pass again: make a new one for whoever is. A line the relay didn't take waits for
    /// the next request.
    ///
    /// - Parameter audience: Whom the passes were made for.
    public func revoke(_ audience: PassAudience) async {
        var state = currentState()
        // A pass dated ahead of the relay's clock lapses that much later, though one has been made again since.
        let time = max(relayNow, state.given[audience]?.latestDate ?? .min)
        state.given[audience] = nil
        if let line = state.lines[audience], line.isRevoked {
            log.debug("The audience was revoked before")
        } else {
            // A block's line already denies, but its life now runs from the revoke.
            let until = state.lines[audience]?.until
            state.lines[audience] = Line(kind: .revoked(since: time), until: until, isPending: true)
            log.info("Revoked an audience's passes")
        }
        save(state)
        await sendLines()
    }

    // MARK: Making

    /// Whether the book makes no pass and keeps no token: a data wipe has begun withdrawing it from the relay, in this
    /// launch or in an earlier one, as the withdrawal it saved says until the wipe erases that, or has erased it.
    var isWithdrawing: Bool {
        isErased || currentState().withdrawal != nil
    }

    /// Throws ``NotificationError/withdrawn`` while the book is leaving the relay.
    private func refuseWhileWithdrawing() throws(NotificationError) {
        guard isWithdrawing else { return }
        log.warning("Refused a pass: the book is leaving the push relay")
        throw .withdrawn
    }

    /// Makes again every pass that's due, and gives them by audience.
    private func renewPasses() async -> [PassAudience: PushPass] {
        let before = currentState()
        let isAnyDue = before.given.contains { isDue($0.value, of: $0.key, in: before, at: relayNow) }
        guard isAnyDue else {
            log.debug("No pass is due")
            return [:]
        }
        guard let key = try? await loadOrCreateInstallKey() else { return [:] }
        guard !isWithdrawing else {
            log.debug("Made no pass again: the book is leaving the push relay")
            return [:]
        }
        // Read again: another call may have changed the book while the key was read.
        var state = currentState()
        let time = relayNow
        let due = state.given.filter { isDue($0.value, of: $0.key, in: state, at: time) }
        var renewed: [PassAudience: PushPass] = [:]
        for (audience, given) in due {
            do {
                let classes = given.pass.classes
                renewed[audience] = try make(for: audience, classes: classes, with: key, in: &state, at: time)
            } catch {
                log.warning("Couldn't make \(due.count - renewed.count) due passes again: \(error)")
                break
            }
        }
        if !renewed.isEmpty {
            save(state)
            log.info("Made \(renewed.count) passes again")
        }
        return renewed
    }

    /// Whether `given`, made for `audience`, is due to be made again at `time`.
    private func isDue(_ given: Given, of audience: PassAudience, in state: State, at time: Int64) -> Bool {
        given.tokenEpoch != state.tokenEpoch
            || given.pass.sealed.first != client.sealingKey.id
            || time - given.madeAt >= policy.renewAfter.components.seconds + jitter(of: audience)
            || given.madeAt - time > Self.madeAheadLimit
            || time >= Self.seconds(given.pass.softEndDate)
    }

    /// The part of the renewal jitter `audience` waits, in seconds: the same for it every time.
    private func jitter(of audience: PassAudience) -> Int64 {
        let value = audience.bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return Int64(value % UInt64(policy.renewJitter.components.seconds + 1))
    }

    /// Makes a pass for `audience` allowing `classes` at `time`, and keeps it in `state`.
    private func make(
        for audience: PassAudience,
        classes: PushClasses,
        with key: SigningKey,
        in state: inout State,
        at time: Int64
    ) throws(NotificationError) -> PushPass {
        let softEnd = time + policy.softLife.components.seconds
        let contents = PushPassLayout.Contents(
            classes: classes,
            madeAt: time,
            softEnd: softEnd,
            audience: audience,
            installKey: key.verifyingKey,
            voipToken: state.voipToken ?? Data(),
            alertToken: state.alertToken ?? Data()
        )
        let sealed: Data
        do {
            sealed = try layout.seal(contents, to: client.sealingKey)
        } catch {
            switch error {
            case .noToken, .tokenTooLong: throw .noPushToken
            case .sealingFailed: throw .sealingFailed
            }
        }
        let pass = PushPass(
            sealed: sealed,
            classes: classes,
            softEndDate: Date(timeIntervalSince1970: TimeInterval(softEnd))
        )
        let latestDate = max(state.given[audience]?.latestDate ?? time, time)
        state.given[audience] = Given(pass: pass, madeAt: time, latestDate: latestDate, tokenEpoch: state.tokenEpoch)
        return pass
    }

    /// A token's bytes from its hex, or nil for none, one that isn't hex, or one longer than a pass carries.
    private func token(_ hex: String?) -> Data? {
        guard let hex, !hex.isEmpty else { return nil }
        guard let bytes = try? Hex.decode(hex), bytes.count <= PushPassLayout.maximumTokenByteCount else {
            log.warning("Left out a device token a pass can't carry")
            return nil
        }
        return bytes
    }

    // MARK: The install key

    /// The install key, made the first time.
    private func loadOrCreateInstallKey() async throws(NotificationError) -> SigningKey {
        if let installKey { return installKey }
        do {
            let key = try await installKeys.loadOrCreate(named: Self.installKeyName)
            installKey = key
            return key
        } catch {
            log.error("Couldn't read or make the install key: \(error)")
            throw .installKeyUnavailable
        }
    }

    /// The install key, or nil when it was never made, so no pass was, or can't be read now; it notes which.
    func existingInstallKey() async -> SigningKey? {
        if let installKey { return installKey }
        do {
            guard let key = try await installKeys.load(named: Self.installKeyName) else {
                log.debug("No pass was made under this install, so its lines wait")
                return nil
            }
            installKey = key
            return key
        } catch {
            log.warning("Couldn't read the install key, so the lines wait: \(error)")
            return nil
        }
    }

    /// The time now by the relay's clock, as far as its answers have told, in whole seconds since 1970: what passes are
    /// dated and lines are timed by.
    var relayNow: Int64 {
        Self.seconds(client.relayTime)
    }

    /// The whole seconds since 1970 of `date`, rounded down.
    static func seconds(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970.rounded(.down))
    }
}
