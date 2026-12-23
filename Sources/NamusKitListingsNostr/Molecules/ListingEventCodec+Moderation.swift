import NamusKitListings
import NamusKitNostr

extension ListingEventCodec {
    /// A moderator's label of `decision` about the listing `id` (NIP-32, kind 1985), ready for the moderator to sign:
    /// the outcome as a label in the format's ``ListingEventFormat/moderationNamespace``, the listing by its address,
    /// and each reason as `["reason", id, title, details?]`, dated when the decision was made.
    ///
    /// Only the outcome, the reasons and the date are written: a decision's fields, appeal and earlier category stay
    /// with the app's moderation tools.
    ///
    /// - Throws: ``ListingsError/notFound`` when `id` isn't the address of a listing in this format.
    public func label(
        _ decision: ModerationDecision,
        for id: Listing.ID,
        by moderator: PublicKey
    ) throws(ListingsError) -> UnsignedEvent {
        guard let address = address(of: id) else { throw .notFound }
        let namespace = format.moderationNamespace
        let reasons = decision.reasons.map { reason in
            Event.Tag("reason", [reason.id, reason.title] + (reason.details.map { [$0] } ?? []))
        }
        return UnsignedEvent(
            author: moderator,
            kind: .label,
            tags: [
                Event.Tag("L", [namespace]),
                Event.Tag("l", [decision.outcome.rawValue, namespace]),
                .address(address)
            ] + reasons,
            createdAt: decision.decisionDate
        )
    }

    /// The listing a moderator's label is about, and the decision it carries; nil when it isn't such a label: not of
    /// kind 1985, with no outcome the kit knows in the format's moderation namespace, or about no listing in this
    /// format.
    ///
    /// It doesn't check who signed the label: take labels only from the app's moderators' keys.
    public func decision(from label: Event) -> (listingID: Listing.ID, decision: ModerationDecision)? {
        let namespace = format.moderationNamespace
        guard label.kind == .label,
              label.tags(named: "L").contains(where: { $0.value == namespace }),
              let outcome = label.tags(named: "l").lazy
                .filter({ $0.values.count == 2 && $0.values[1] == namespace })
                .compactMap({ ModerationDecision.Outcome(rawValue: $0.values[0]) }).first,
              let id = label.tags(named: "a").lazy
                .compactMap({ $0.value.flatMap(Listing.ID.init(rawValue:)) })
                .first(where: { address(of: $0) != nil }) else {
            return nil
        }
        let reasons = label.tags(named: "reason").compactMap { tag -> ModerationDecision.Reason? in
            guard tag.values.count >= 2 else { return nil }
            let details = tag.values.dropFirst(2).first
            return ModerationDecision.Reason(id: tag.values[0], title: tag.values[1], details: details)
        }
        return (id, ModerationDecision(outcome: outcome, reasons: reasons, decisionDate: label.createdAt))
    }
}
