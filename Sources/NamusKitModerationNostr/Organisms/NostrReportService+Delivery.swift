import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

extension NostrReportService {
    /// The signer that seals or signs `report`: a one-time key of its ticket's own for an anonymous reason, else the
    /// reporter's.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when the one-time key can't be read or kept.
    func sealer(for report: Report, isAnonymous: Bool) async throws(ModerationError) -> any NostrSigner {
        guard isAnonymous else { return signer }
        do {
            let key = try await oneTimeKeys.key(for: ReportTicket.Number(report.id))
            return LocalSigner(key, limits: wrapping.limits)
        } catch {
            log.error("Couldn't keep the one-time key of an anonymous report: \(error)")
            throw .storeFailed
        }
    }

    /// Sends `event`, the NIP-56 report of `report`, as the delivery says, sealed or signed by the reporter's signer,
    /// or by the ticket's one-time key when the report `isAnonymous`.
    ///
    /// - Throws: ``ModerationError/refused`` for a public report that carries a contact or evidence, before any key is
    ///   made; what ``sealer(for:isAnonymous:)`` throws; and what
    ///   ``publish(under:way:work:mayRemake:isRedatable:make:)`` throws.
    func deliver(_ event: ReportEvent, of report: Report, isAnonymous: Bool) async throws(ModerationError) {
        if delivery == .publicly, report.answers.contact != nil || report.evidence.isEmpty == false {
            log.warning("A public report carries a contact or evidence, which are the operator's alone: refused")
            throw .refused
        }
        let sealer = try await sealer(for: report, isAnonymous: isAnonymous)
        let rumor = event.unsigned(author: sealer.publicKey, createdAt: report.creationDate)
        switch delivery {
        case .privately(let pinnedKey, let relay):
            let recipient = await source.reportKey() ?? pinnedKey
            let plan = PublishPlan(relays: [relay], acceptance: .these([relay]), proofOfWork: proofOfWork)
            try await publish(under: plan, way: "privately", work: proofOfWork) { work async throws(SignerError) in
                try await wrap(rumor, recipient, sealer, work)
            }
        case .publicly:
            let plan = PublishPlan(proofOfWork: proofOfWork)
            try await publish(
                under: plan, way: "publicly", work: nil, isRedatable: false
            ) { work async throws(SignerError) in
                var unsigned = rumor
                if let work {
                    unsigned = await mine(work, rumor)
                }
                return try await unsigned.signed(by: sealer)
            }
        }
    }

    /// Makes an event with `work` done on it, publishes it under `plan`, and reads the verdict: made again once, with
    /// the work a relay asks for, or a new date when `isRedatable`, when the verdict asks for that and `mayRemake`.
    ///
    /// - Parameters:
    ///   - plan: The relays the event goes to, which of them must take it, and the most work it may have.
    ///   - way: How it's delivered, for the log.
    ///   - work: The work to do on the event; nil for none.
    ///   - mayRemake: Whether the event may be made again.
    ///   - isRedatable: Whether making it again gives it a new date, as a gift wrap's is set anew.
    ///   - make: Makes the event, with the work given done on it, and seals or signs it.
    /// - Throws: ``ModerationError/rateLimited(retryAfter:)`` for a relay that takes no more for now, or work it asks
    ///   for again after the event was made again; ``ModerationError/unavailable`` for a relay that failed or didn't
    ///   answer, or found the event too old again; ``ModerationError/refused`` for a relay's refusal, an event no relay
    ///   is sent because it would refuse it, and a signer that won't seal or sign.
    private func publish(
        under plan: PublishPlan,
        way: String,
        work: ProofOfWork?,
        mayRemake: Bool = true,
        isRedatable: Bool = true,
        make: (ProofOfWork?) async throws(SignerError) -> Event
    ) async throws(ModerationError) {
        let event: Event
        do throws(SignerError) {
            event = try await make(work)
        } catch {
            log.warning("Couldn't seal or sign a report: \(error)")
            throw Self.moderationError(for: error)
        }
        let result = await pool.publish(event, plan: plan)
        switch result.verdict {
        case .accepted, .held:
            // No held answer is planned, so a relay that holds a report keeps it, as one that takes it does.
            log.info("Sent a report \(public: way): \(public: result.verdict)")
        case .retry(let after):
            log.warning("Sending a report \(public: way) came to \(public: result.verdict): it waits")
            throw Self.isRateLimited(result) ? .rateLimited(retryAfter: after) : .unavailable
        case .remake(.moreWork(let bits)) where mayRemake:
            log.notice("Sending a report \(public: way) came to \(public: result.verdict): mined again")
            var more = plan.proofOfWork
            more?.targetBits = bits
            try await publish(under: plan, way: way, work: more, mayRemake: false, isRedatable: isRedatable, make: make)
        case .remake(.tooOld) where mayRemake && isRedatable:
            log.notice("Sending a report \(public: way) came to \(public: result.verdict): made again")
            try await publish(under: plan, way: way, work: work, mayRemake: false, isRedatable: true, make: make)
        case .remake(.moreWork):
            log.warning("Sending a report \(public: way) came to \(public: result.verdict) again: it waits")
            throw .rateLimited(retryAfter: nil)
        case .remake(.tooOld):
            log.warning("Sending a report \(public: way) came to \(public: result.verdict): it can't be dated anew now")
            throw isRedatable ? .unavailable : .refused
        case .refused, .refusedLocally:
            log.error("Sending a report \(public: way) came to \(public: result.verdict)")
            throw .refused
        }
    }

    /// Whether a relay's answer in `result` means it takes no more for now, as NamusKitNostr's one reading of an
    /// answer says, rather than that it failed or didn't answer.
    private static func isRateLimited(_ result: PublishResult) -> Bool {
        result.outcomes.values.contains { outcome in
            guard case .refused(let reason) = outcome else { return false }
            return reason.meaning(held: nil) == .retrySoon
        }
    }

    /// What a signer's failure means for the report: one that can't answer now is tried again later; one that says no,
    /// or answers wrongly, refuses it.
    private static func moderationError(for error: SignerError) -> ModerationError {
        switch error {
        case .unavailable, .timedOut, .cancelled: .unavailable
        case .refused, .invalidAnswer, .malformed: .refused
        }
    }
}

/// The one-time keys that seal anonymous reports, one for each ticket, kept together in one entry of a secret store,
/// so a report filed again is sealed by the key it was sealed by before.
///
/// An actor, so two reports filed at once never write the entry over each other's key.
actor OneTimeKeys {
    /// The secret store's entry that holds the keys.
    static let entry = "moderation-nostr.one-time-keys"

    private let store: any SecretStore

    /// The keys kept in `store`.
    init(store: any SecretStore) {
        self.store = store
    }

    /// The key that seals the report with ticket `number`: the one kept for it, else a new one, kept before it's
    /// given.
    ///
    /// - Throws: What the store throws, as while the device is locked, and a `DecodingError` or `NostrError` for an
    ///   entry that holds no keys.
    func key(for number: ReportTicket.Number) throws -> PrivateKey {
        var keys = try kept()
        if let kept = keys[number.rawValue] {
            return try PrivateKey(rawRepresentation: kept)
        }
        let key = PrivateKey()
        keys[number.rawValue] = key.rawRepresentation
        try store.save(JSONEncoder().encode(keys), to: Self.entry)
        return key
    }

    /// Removes every key kept, for a data wipe.
    ///
    /// - Throws: What the store throws, as while the device is locked.
    func removeAll() throws {
        try store.remove(Self.entry)
    }

    /// The keys kept, by ticket number.
    private func kept() throws -> [String: Data] {
        guard let data = try store.load(Self.entry) else { return [:] }
        return try JSONDecoder().decode([String: Data].self, from: data)
    }
}
