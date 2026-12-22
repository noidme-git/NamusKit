import NamusKitCore
import NamusKitIdentity

extension PersonID {
    /// The person whose public identity has `fingerprint`, named by its 64 lowercase hexadecimal digits: one person
    /// whatever carried their messages, so what any kit keeps by person, such as a mute, is theirs everywhere.
    ///
    /// ```swift
    /// try mutes.mute(PersonID(contact.id), for: .oneWeek)
    /// ```
    public init(_ fingerprint: Fingerprint) {
        // 64 hexadecimal digits are never empty, so they always make an identifier.
        guard let person = PersonID(rawValue: fingerprint.hexEncodedString()) else {
            preconditionFailure("A fingerprint's 64 hexadecimal digits make a person's identifier")
        }
        self = person
    }
}

extension Fingerprint {
    /// The fingerprint `person` names, when `PersonID(_:)` named them by it; nil for a person named any other way,
    /// such as by an account.
    public init?(_ person: PersonID) {
        guard let fingerprint = try? Fingerprint(hexEncoded: person.rawValue), PersonID(fingerprint) == person else {
            return nil
        }
        self = fingerprint
    }
}
