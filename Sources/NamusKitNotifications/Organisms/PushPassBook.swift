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
/// // People this device doesn't know, through the public pass, bound to the key they write to its person at:
/// let publicPass = try await passes.pass(for: .everyone, classes: [.message], boundTo: inboxKey)
///
/// // When the app opens, and each time `relay.sealingKeyUpdates()` gives a key:
/// send(await passes.renewDue())
/// ```
///
/// The public pass, the one for ``PassAudience/everyone``, carries the alert token alone, and a push through it must
/// prove a write to the key it's bound to, as ``pass(for:classes:boundTo:)`` says. A device has one at most.
///
/// A pass is made again, and given back to be sent to its holder, when it's older than the policy's
/// ``PassPolicy/renewAfter`` and the part of ``PassPolicy/renewJitter`` its audience waits, when it's past its soft
/// end, when the relay has moved to another key, and when the device's tokens change; the public pass, too, when the
/// client's configuration names the app by another ID.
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
    ///     and renewed, and lines sent, as counts and outcomes, never tokens, audiences, passes or keys, not even
    ///     redacted.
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
    /// The pass for ``PassAudience/everyone`` is the public pass, the one this device publishes for people it doesn't
    /// know. It carries the alert token alone, so its holders never ring the device, the app's
    /// ``PushRelayConfiguration/appID``, and `boundKey`: a push through it must prove a write to that key, such as a
    /// message sealed to the person, which the relay saw lately. A push through it shows the relay the key beside the
    /// device's token, though it keeps neither.
    ///
    /// - Parameters:
    ///   - audience: Whom the pass is for.
    ///   - classes: The classes of push it allows. A pass made before for other classes is made again.
    ///   - boundKey: For ``PassAudience/everyone`` alone, and needed for it: the 32 bytes of the key people write to
    ///     the person at. A public pass bound to another key is made again, and the one before still works until it
    ///     lapses: revoke ``PassAudience/everyone`` first to end it.
    /// - Returns: The pass, to give to the audience's holder, or to publish for everyone.
    /// - Throws: ``NotificationError/noPushToken`` before the device has a token a pass can carry, or an alert token
    ///   for a public pass, ``NotificationError/installKeyUnavailable`` when the install key can't be read or made now,
    ///   ``NotificationError/audienceRevoked`` for an audience revoked before, ``NotificationError/withdrawn`` once the
    ///   book has begun leaving the relay in a data wipe, in this launch or in one before whose wipe hasn't erased the
    ///   book yet, and ``NotificationError/sealingFailed`` if the pass can't be sealed.
    /// - Precondition: `boundKey` is given for ``PassAudience/everyone`` alone, and is 32 bytes; the client's
    ///   configuration names the app's ``PushRelayConfiguration/appID`` for it.
    public func pass(
        for audience: PassAudience,
        classes: PushClasses,
        boundTo boundKey: Data? = nil
    ) async throws(NotificationError) -> PushPass {
        precondition((audience == .everyone) == (boundKey != nil), "The public pass, and it alone, is bound to a key.")
        precondition(
            boundKey.map { $0.count == PushPassLayout.boundKeyByteCount } ?? true,
            "A public pass is bound to a key of 32 bytes."
        )
        precondition(
            boundKey == nil || client.configuration.appID != nil,
            "A public pass carries the app's ID: name it in the push relay's configuration."
        )
        let binding = boundKey.flatMap { publicBinding(boundTo: $0) }
        // Checked before the key is read, so leaving the relay makes no key, and again after, so a call that waited for
        // the key while a withdrawal began makes nothing either.
        try refuseWhileWithdrawing()
        let key = try await loadOrCreateInstallKey()
        try refuseWhileWithdrawing()
        var state = currentState()
        // The audience the pass carries: the person's own, or the public pass's, a fresh one after a revoke.
        let carried = audience == .everyone ? state.publicAudience ?? PassAudience() : audience
        guard state.lines[carried]?.isRevoked != true else {
            log.warning("Refused a pass for a revoked audience")
            throw .audienceRevoked
        }
        let time = relayNow
        if let given = state.given[carried], given.pass.classes == classes, given.binding == binding,
           !isDue(given, of: carried, in: state, at: time) {
            log.debug("Gave the pass made before")
            return given.pass
        }
        let pass: PushPass
        do {
            pass = try make(for: carried, classes: classes, binding: binding, with: key, in: &state, at: time)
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
    ///   token, or the public pass while the client's configuration names no app ID, stays due and is made at a later
    ///   call.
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
    /// - Returns: The passes made again, by audience, to send again to their holders. A pass that couldn't be made
    ///   again stays due, as ``renewDue()`` says. A token that isn't hex, or is longer than a pass carries, counts as
    ///   none. Once the book has begun leaving the relay in a data wipe, it keeps no token and makes nothing.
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
    /// The audience is never given a pass again: make a new one for whoever is. Revoking ``PassAudience/everyone``
    /// revokes the public pass every holder has, and the next public pass is a new one, which the revoke doesn't reach.
    /// A line the relay didn't take waits for the next request.
    ///
    /// - Parameter audience: Whom the passes were made for.
    public func revoke(_ audience: PassAudience) async {
        var state = currentState()
        let carried: PassAudience
        if audience == .everyone {
            guard let publicAudience = state.publicAudience else {
                log.debug("There's no public pass to revoke")
                return
            }
            carried = publicAudience
        } else {
            carried = audience
        }
        // A pass dated ahead of the relay's clock lapses that much later, though one has been made again since.
        let time = max(relayNow, state.given[carried]?.latestDate ?? .min)
        state.given[carried] = nil
        if let line = state.lines[carried], line.isRevoked {
            log.debug("The audience was revoked before")
        } else {
            // A block's line already denies, but its life now runs from the revoke.
            let until = state.lines[carried]?.until
            state.lines[carried] = Line(kind: .revoked(since: time), until: until, isPending: true)
            log.info("Revoked an audience's passes")
        }
        save(state)
        await sendLines()
    }

    // MARK: Withdrawing and tokens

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
    func loadOrCreateInstallKey() async throws(NotificationError) -> SigningKey {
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
