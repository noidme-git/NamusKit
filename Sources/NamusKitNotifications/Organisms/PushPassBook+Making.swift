import Foundation
import NamusKitIdentity

// Making passes: a pass for one person or the public pass, sealed to the relay's key, and made again when it's due.

extension PushPassBook {
    /// Makes again every pass that's due, and gives them by audience, the public pass under
    /// ``PassAudience/everyone``. A pass that can't be made, such as the public pass while the device has no alert
    /// token or the client's configuration names no app ID, stays due and holds back no other.
    func renewPasses() async -> [PassAudience: PushPass] {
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
        var failures: [NotificationError] = []
        for (audience, given) in due {
            let binding: PublicBinding?
            if let made = given.binding {
                // Made again for the app's ID the configuration names now: while it names none, the pass stays due.
                guard let current = publicBinding(boundTo: made.boundKey) else {
                    log.warning("Left the public pass due: the push relay's configuration names no app ID")
                    continue
                }
                binding = current
            } else {
                binding = nil
            }
            do {
                let pass = try make(
                    for: audience,
                    classes: given.pass.classes,
                    binding: binding,
                    with: key,
                    in: &state,
                    at: time
                )
                renewed[binding == nil ? audience : .everyone] = pass
            } catch {
                failures.append(error)
            }
        }
        if let failure = failures.first {
            log.warning("Couldn't make \(failures.count) due passes again: \(failure)")
        }
        if !renewed.isEmpty {
            save(state)
            log.info("Made \(renewed.count) passes again")
        }
        return renewed
    }

    /// Whether `given`, made for `audience`, is due to be made again at `time`.
    func isDue(_ given: Given, of audience: PassAudience, in state: State, at time: Int64) -> Bool {
        given.tokenEpoch != state.tokenEpoch
            || given.pass.sealed.first != client.sealingKey.id
            || given.binding.map { $0.appID != client.configuration.appID } ?? false
            || time - given.madeAt >= policy.renewAfter.components.seconds + jitter(of: audience)
            || given.madeAt - time > Self.madeAheadLimit
            || time >= Self.seconds(given.pass.softEndDate)
    }

    /// The part of the renewal jitter `audience` waits, in seconds: the same for it every time.
    private func jitter(of audience: PassAudience) -> Int64 {
        let value = audience.bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return Int64(value % UInt64(policy.renewJitter.components.seconds + 1))
    }

    /// The public pass's binding to `boundKey`, for the app's ID the client's configuration names now; nil while it
    /// names none.
    func publicBinding(boundTo boundKey: Data) -> PublicBinding? {
        client.configuration.appID.map { PublicBinding(boundKey: boundKey, appID: $0) }
    }

    /// Makes a pass for `audience` allowing `classes` at `time`, the public pass when it has a `binding`, and keeps it
    /// in `state`.
    func make( // swiftlint:disable:this function_parameter_count - a pass's five inputs and the book it goes in
        for audience: PassAudience,
        classes: PushClasses,
        binding: PublicBinding?,
        with key: SigningKey,
        in state: inout State,
        at time: Int64
    ) throws(NotificationError) -> PushPass {
        let holder: PushPassLayout.Holder = if let binding {
            .anyone(boundKey: binding.boundKey, appID: Data(binding.appID.utf8))
        } else {
            .person(voipToken: state.voipToken ?? Data())
        }
        let softEnd = time + policy.softLife.components.seconds
        let contents = PushPassLayout.Contents(
            classes: classes,
            madeAt: time,
            softEnd: softEnd,
            audience: audience,
            installKey: key.verifyingKey,
            holder: holder,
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
        state.given[audience] = Given(
            pass: pass,
            madeAt: time,
            latestDate: latestDate,
            tokenEpoch: state.tokenEpoch,
            binding: binding
        )
        return pass
    }
}
