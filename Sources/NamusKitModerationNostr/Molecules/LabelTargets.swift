import NamusKitCore
import NamusKitModeration
import NamusKitNostr

/// What an operator feed asks the relays for the labels of, from the subjects it follows: their addresses, event IDs
/// and people as `a`, `e` and `p` tags write them; and the subject a label's target names.
///
/// A subject's identifier is read in Nostr's own spelling: an address as its `a` tag writes it, an event's ID in
/// lowercase hex, and a person by the key the app's ``PersonKeys`` gives them. A subject is followed by its own
/// identifier and by where it sits; a photo's or video's own identifier, a content hash, names nothing a label targets,
/// so only where it sits is followed, and an identifier that's neither an address nor an event ID isn't followed.
/// Pure value code: it doesn't log.
struct LabelTargets: Sendable, Hashable {
    /// The addresses followed, as `a` tags write them.
    private(set) var addresses: Set<String> = []
    /// The events followed, by their IDs in lowercase hex.
    private(set) var events: Set<String> = []
    /// The people followed, by their keys in lowercase hex.
    private(set) var people: Set<String> = []
    /// The subjects' identifiers the labels are kept for: their own, and where they sit.
    private(set) var identifiers: Set<ContentID> = []
    /// How many identifiers name nothing a label can target, such as a conversation's.
    private(set) var unfollowable = 0

    /// The targets of `subjects`, with people's keys from `keys`.
    init(_ subjects: Set<ReportSubject>, keys: PersonKeys) {
        for subject in subjects {
            identifiers.insert(subject.subjectID)
            switch subject.kind {
            case .person:
                if let person = PersonID(rawValue: subject.subjectID.rawValue), let key = keys.key(for: person) {
                    people.insert(key.hexEncodedString())
                } else {
                    unfollowable += 1
                }
            case .media:
                break
            case .item, .message:
                insert(subject.subjectID)
            }
            if let context = subject.context {
                identifiers.insert(context)
                insert(context)
            }
        }
    }

    /// Follows `identifier` as an address or an event ID, whichever it is.
    private mutating func insert(_ identifier: ContentID) {
        if let address = Event.Address(tagValue: identifier.rawValue) {
            addresses.insert(address.tagValue)
        } else if let id = try? Event.ID(hexEncoded: identifier.rawValue) {
            events.insert(id.hexEncodedString())
        } else {
            unfollowable += 1
        }
    }

    /// The filters that ask `authors` for their labels in `namespace` on these targets: one per kind of tag that has
    /// any, since a filter's tag conditions must all hold.
    func filters(authors: Set<PublicKey>, namespace: String) -> [Filter] {
        let byTag: [(Filter.TagName, Set<String>)] = [("a", addresses), ("e", events), ("p", people)]
        return byTag.filter { !$0.1.isEmpty }.map { name, values in
            Filter(authors: authors, kinds: [.label], tags: ["L": [namespace], name: values])
        }
    }

    /// The subject a label names among `targets`, by its identifier, with the person it is when it's a person; nil
    /// for a relay, a topic, or an identifier too long for a subject's.
    ///
    /// A person is a label's subject only when the label names no event or address: one that does names its author
    /// beside it to say whose it is, as NIP-32 labels often do, and a removal of a person's one thing never removes
    /// everything they made.
    static func subjects(
        in targets: [LabelEvent.Target],
        keys: PersonKeys
    ) -> [(identifier: ContentID, person: PersonID?)] {
        let namesContent = targets.contains { target in
            switch target {
            case .event, .address: true
            case .person, .relay, .topic: false
            }
        }
        return targets.compactMap { target -> (identifier: ContentID, person: PersonID?)? in
            switch target {
            case .event(let id):
                ContentID(rawValue: id.hexEncodedString()).map { ($0, nil) }
            case .address(let address):
                ContentID(rawValue: address.tagValue).map { ($0, nil) }
            case .person(let key):
                namesContent ? nil : person(for: key, keys: keys).flatMap { person in
                    ContentID(rawValue: person.rawValue).map { ($0, person) }
                }
            case .relay, .topic:
                nil
            }
        }
    }

    /// The person `key` is: as `keys` names them, or by their key's `npub` when `keys` knows them by no one.
    static func person(for key: PublicKey, keys: PersonKeys) -> PersonID? {
        keys.person(for: key) ?? PersonKeys.npub.person(for: key)
    }
}
