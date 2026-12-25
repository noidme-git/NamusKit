import NamusKitListings
import NamusKitModeration
import NamusKitNostr

extension ListingEventCodec {
    /// A moderator's label of `decision` about the listing `id` (NIP-32, kind 1985), ready for the moderator to sign:
    /// a `LabelEvent` with the outcome as a label in the format's ``ListingEventFormat/moderationNamespace``, the
    /// listing by its address, and each reason as `["reason", id, title, details?]`, dated when the decision was made.
    ///
    /// Only the outcome, the reasons and the date are written: a decision's fields, appeal and earlier category stay
    /// with the app's moderation tools.
    ///
    /// - Throws: `ListingsError.notFound` when `id` isn't the address of a listing in this format.
    public func label(
        _ decision: ModerationDecision,
        for id: Listing.ID,
        by moderator: PublicKey
    ) throws(ListingsError) -> UnsignedEvent {
        guard let address = address(of: id) else { throw .notFound }
        let reasons = decision.reasons.map { reason in
            Event.Tag("reason", [reason.id, reason.title] + (reason.details.map { [$0] } ?? []))
        }
        return LabelEvent(
            labels: [LabelEvent.Label(namespace: format.moderationNamespace, value: decision.outcome.rawValue)],
            targets: [.address(address)],
            tags: reasons
        ).unsigned(author: moderator, createdAt: decision.decisionDate)
    }

    /// The listing a moderator's label is about, and the decision it carries; nil when it isn't such a label: not a
    /// `LabelEvent`, with no outcome the kit knows among its labels in the format's moderation namespace, read by
    /// NIP-32's rules, or about no listing in this format.
    ///
    /// It doesn't check who signed the label: take labels only from the app's moderators' keys.
    public func decision(from label: Event) -> (listingID: Listing.ID, decision: ModerationDecision)? {
        guard let labels = try? LabelEvent(parsing: label),
              let outcome = labels.labels.lazy
                .filter({ $0.namespace == format.moderationNamespace })
                .compactMap({ ModerationDecision.Outcome(rawValue: $0.value) }).first,
              let id = labels.targets.lazy
                .compactMap({ target -> Listing.ID? in
                    guard case .address(let address) = target else { return nil }
                    return Listing.ID(rawValue: address.tagValue)
                })
                .first(where: { address(of: $0) != nil }) else {
            return nil
        }
        let reasons = labels.tags.filter({ $0.name == "reason" }).compactMap { tag -> ModerationDecision.Reason? in
            guard tag.values.count >= 2 else { return nil }
            let details = tag.values.dropFirst(2).first
            return ModerationDecision.Reason(id: tag.values[0], title: tag.values[1], details: details)
        }
        return (id, ModerationDecision(outcome: outcome, reasons: reasons, decisionDate: label.createdAt))
    }
}
