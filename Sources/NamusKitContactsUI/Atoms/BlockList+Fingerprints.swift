import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration

extension BlockList.Snapshot {
    /// The people the list blocks whom a fingerprint names, as NamusKitContacts names people, in the order they were
    /// blocked. Its words, topics and subjects, and people named any other way, such as by an account, aren't people
    /// the contact screens know.
    var blockedFingerprints: [Fingerprint] {
        let people = items.compactMap { item, date -> (person: PersonID, date: Date)? in
            guard case .person(let person) = item else { return nil }
            return (person, date)
        }
        // Two blocked at the same moment keep one order, by their identifiers.
        return people
            .sorted { ($0.date, $0.person.rawValue) < ($1.date, $1.person.rawValue) }
            .compactMap { Fingerprint($0.person) }
    }
}
