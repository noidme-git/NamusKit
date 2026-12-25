import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

extension Report {
    /// The report as a NIP-56 report (kind 1984), as the operator's intake reads it: the subject in the target tags
    /// Nostr names it by, the person's details as the comment, then extra tags for the rest of the report.
    ///
    /// The subject is named in Nostr's own spelling, and its people by the keys `keys` gives:
    ///
    /// - a person: their key, `["p", key, category]`;
    /// - an item: its address, `["a", address, category]`, then its author's key; an owner, when the subject names one,
    ///   must be the address's author;
    /// - a message: its event ID, `["e", id, category]`, then its author's key;
    /// - a photo or video: its SHA-256, `["x", hash, category]`, then what holds it when where it sits is an item's
    ///   address or an event ID, `["a", address, category]` or `["e", id, category]`, then `["server", url]` when the
    ///   subject says where it's kept, then its owner's key.
    ///
    /// The extra tags follow, in this order: `["reason", id]`, `["report", id]`, `["on-behalf", "true"]` when the
    /// person reports for someone else, `["contact", text]` when they gave one, `["link", url]` for each link, and one
    /// `["evidence", …]` for each piece of evidence: `["evidence", "message", id, proof in base64]`,
    /// `["evidence", "media", id]` and `["evidence", "link", url]`. So the operator holds everything the report's
    /// ``Report/recordDigest`` is worked out over: the subject's kind, from the target tags, and the date, from the
    /// event's, which is the report's ``creationDate``.
    ///
    /// Pure value code: it doesn't log.
    ///
    /// - Parameters:
    ///   - category: The NIP-56 category the report's reason is sent under.
    ///   - keys: The keys of the app's people.
    /// - Throws: ``ModerationError/refused`` for a subject no report can name on Nostr: a person or owner `keys` has no
    ///   key for, an item's owner who isn't its address's author, a photo with no owner, or an identifier Nostr
    ///   doesn't name the subject by, such as an item's that isn't an address.
    func reportEvent(category: ReportEvent.Category, keys: PersonKeys) throws(ModerationError) -> ReportEvent {
        ReportEvent(
            target: try subject.reportTarget(keys: keys),
            category: category,
            comment: details,
            tags: extraTags
        )
    }

    /// The tags after the target's: the reason, the report's identifier, the answers and the evidence, in order.
    private var extraTags: [Event.Tag] {
        var tags = [Event.Tag("reason", [reasonID.rawValue]), Event.Tag("report", [id.rawValue])]
        if answers.isOnBehalf == true {
            tags.append(Event.Tag("on-behalf", ["true"]))
        }
        if let contact = answers.contact {
            tags.append(Event.Tag("contact", [contact]))
        }
        tags += answers.links.map { Event.Tag("link", [$0.absoluteString]) }
        tags += evidence.map(\.tag)
        return tags
    }
}

extension ReportSubject {
    /// What a NIP-56 report names as this subject, its people by the keys `keys` gives.
    ///
    /// - Throws: ``ModerationError/refused`` when there's none, as ``Report/reportEvent(category:keys:)`` says.
    func reportTarget(keys: PersonKeys) throws(ModerationError) -> ReportEvent.Target {
        switch kind {
        case .person:
            return .person(try ownerKey(keys))
        case .item:
            guard let address = Event.Address(tagValue: subjectID.rawValue) else { throw .refused }
            if owner != nil, try ownerKey(keys) != address.author {
                throw .refused
            }
            return .address(address)
        case .message:
            guard let id = try? Event.ID(hexEncoded: subjectID.rawValue) else { throw .refused }
            return .event(id, author: try ownerKey(keys))
        case .media:
            guard Self.isSHA256(subjectID.rawValue) else { throw .refused }
            let holder = context.flatMap(Self.holder)
            return .blob(sha256: subjectID.rawValue, holder: holder, server: url, author: try ownerKey(keys))
        }
    }

    /// What holds a photo or video that sits at `context`: the item at an address, or the event an ID names; nil for
    /// an identifier that's neither, such as a conversation's.
    private static func holder(_ context: ContentID) -> ReportEvent.Holder? {
        if let address = Event.Address(tagValue: context.rawValue) {
            return .address(address)
        }
        return (try? Event.ID(hexEncoded: context.rawValue)).map(ReportEvent.Holder.event)
    }

    /// The key of the subject's owner.
    ///
    /// - Throws: ``ModerationError/refused`` when the subject names no owner, or `keys` has no key for them.
    private func ownerKey(_ keys: PersonKeys) throws(ModerationError) -> PublicKey {
        guard let owner, let key = keys.key(for: owner) else { throw .refused }
        return key
    }

    /// Whether `text` is a SHA-256 as NIP-56 writes it: 64 lowercase hex digits.
    private static func isSHA256(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }
}

extension Evidence {
    /// The evidence as a report's `evidence` tag: its kind, then what it names, and a message's proof in base64.
    fileprivate var tag: Event.Tag {
        switch self {
        case .message(let id, let proof):
            Event.Tag("evidence", ["message", id.rawValue, proof.base64EncodedString()])
        case .media(let id):
            Event.Tag("evidence", ["media", id.rawValue])
        case .link(let url):
            Event.Tag("evidence", ["link", url.absoluteString])
        }
    }
}
