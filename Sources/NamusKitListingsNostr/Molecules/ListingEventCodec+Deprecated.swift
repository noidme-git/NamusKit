import NamusKitCore
import NamusKitListings
import NamusKitModeration
import NamusKitNostr

// The moderators' label writer and reader 0.1.0 had, kept for one minor as forwarders onto the operator's coarse words:
// NamusKitModerationNostr's `OperatorFeed` reads the operator's labels now, and ``ListingModerationLabels`` maps a
// listing's. Neither writes or reads a reason: a public label carries none.
extension ListingEventCodec {
    /// A moderator's label of `decision` about the listing `id` (NIP-32, kind 1985), ready for the moderator to sign:
    /// the coarse word for its outcome in the format's moderation namespace, "removed" for a removal and "warning" for
    /// a restriction, on the listing's address, dated when the decision was made. No reason is written.
    ///
    /// - Throws: `ListingsError.notFound` when `id` isn't the address of a listing in this format, and
    ///   `ListingsError.unsupported` for an outcome no coarse word says.
    @available(*, deprecated, message: "Label a listing with the coarse words an OperatorFeed reads; no reasons.")
    public func label(
        _ decision: ModerationDecision,
        for id: Listing.ID,
        by moderator: PublicKey
    ) throws(ListingsError) -> UnsignedEvent {
        guard let address = address(of: id) else { throw .notFound }
        let word = switch decision.outcome {
        case .removed: "removed"
        case .restricted: "warning"
        case .approved, .rejected, .amended, .reinstated, .dismissed: throw ListingsError.unsupported
        }
        return LabelEvent(
            labels: [LabelEvent.Label(namespace: format.unreadModerationNamespace, value: word)],
            targets: [.address(address)]
        ).unsigned(author: moderator, createdAt: decision.decisionDate)
    }

    /// The listing a moderator's label is about, and the decision its coarse word carries, as
    /// ``ListingModerationLabels`` reads it in the format's moderation namespace with the label's signer as the
    /// operator; nil when it isn't such a label: not a `LabelEvent`, with no coarse word in that namespace, read by
    /// NIP-32's rules, or about no listing in this format. No reason is read.
    ///
    /// It doesn't check who signed the label: take labels only from the app's moderators' keys.
    @available(*, deprecated, message: "Read labels through an OperatorFeed and map them with ListingModerationLabels.")
    public func decision(from label: Event) -> (listingID: Listing.ID, decision: ModerationDecision)? {
        guard let labels = try? LabelEvent(parsing: label),
              let issuer = PersonKeys.npub.person(for: label.author),
              let id = labels.targets.lazy
                .compactMap({ target -> Listing.ID? in
                    guard case .address(let address) = target else { return nil }
                    return Listing.ID(rawValue: address.tagValue)
                })
                .first(where: { address(of: $0) != nil }),
              let subject = ContentID(rawValue: id.rawValue) else {
            return nil
        }
        let read = labels.labels.map { word in
            ContentLabel(
                subjectID: subject, namespace: word.namespace, value: word.value, issuer: issuer,
                issuedDate: label.createdAt
            )
        }
        let mapping = ListingModerationLabels(operators: [issuer], namespace: format.unreadModerationNamespace)
        return mapping.moderation(of: id, from: read).map { (listingID: id, decision: $0.decision) }
    }
}
