import Foundation
import NamusKitIdentity

// Making passes: a pass for one person or the public pass, sealed to the relay's key, and made again when it's due.

extension PushPassBook {
    /// Makes again every pass that's due, and gives them by audience, the public pass under
    /// ``PassAudience/everyone``. A pass that can't be made, such as the public pass while the device has no alert
    /// token, stays due and holds back no other.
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
        var failure: NotificationError?
        for (audience, given) in due {
            do {
                let pass = try make(
                    for: audience,
                    classes: given.pass.classes,
                    boundTo: given.boundKey,
                    with: key,
                    in: &state,
                    at: time
                )
                renewed[given.boundKey == nil ? audience : .everyone] = pass
            } catch {
                failure = failure ?? error
            }
        }
        if let failure {
            log.warning("Couldn't make \(due.count - renewed.count) due passes again: \(failure)")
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
            || time - given.madeAt >= policy.renewAfter.components.seconds + jitter(of: audience)
            || given.madeAt - time > Self.madeAheadLimit
            || time >= Self.seconds(given.pass.softEndDate)
    }

    /// The part of the renewal jitter `audience` waits, in seconds: the same for it every time.
    private func jitter(of audience: PassAudience) -> Int64 {
        let value = audience.bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return Int64(value % UInt64(policy.renewJitter.components.seconds + 1))
    }

    /// Makes a pass for `audience` allowing `classes` at `time`, the public pass when it's bound to `boundKey`, and
    /// keeps it in `state`.
    func make( // swiftlint:disable:this function_parameter_count - a pass's five inputs and the book it goes in
        for audience: PassAudience,
        classes: PushClasses,
        boundTo boundKey: Data?,
        with key: SigningKey,
        in state: inout State,
        at time: Int64
    ) throws(NotificationError) -> PushPass {
        let holder: PushPassLayout.Holder
        if let boundKey {
            guard let appID = client.configuration.appID else {
                preconditionFailure("A public pass carries the app's ID: name it in the push relay's configuration.")
            }
            holder = .anyone(boundKey: boundKey, appID: Data(appID.utf8))
        } else {
            holder = .person(voipToken: state.voipToken ?? Data())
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
            boundKey: boundKey
        )
        return pass
    }
}
