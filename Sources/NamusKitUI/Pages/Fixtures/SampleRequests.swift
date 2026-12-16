import Foundation

/// What a request between the person using the app and someone else asks for.
enum SampleRequestKind: CaseIterable, Equatable {
    /// Interest in each other, the first step to connecting.
    case interest
    /// To see the photos a person keeps back.
    case photos
    /// A person's contact details.
    case contact
    /// A person's horoscope, with their time and place of birth.
    case horoscope

    /// What the request asks for, in the app's words: as the other person asked it of the person using the app where
    /// it was `received`, and as the person using the app asked it otherwise.
    func words(received: Bool) -> String {
        switch (self, received) {
        case (.interest, true): "Sent you interest"
        case (.photos, true): "Asked to see your photos"
        case (.contact, true): "Asked for your contact details"
        case (.horoscope, true): "Asked for your horoscope"
        case (.interest, false): "You sent interest"
        case (.photos, false): "You asked to see their photos"
        case (.contact, false): "You asked for their contact details"
        case (.horoscope, false): "You asked for their horoscope"
        }
    }
}

/// One request between the person using the app and one of the sample's people: who it's with, who made it, what it
/// asks for, where it stands, when it was made, and whether the person using the app has seen it yet.
struct SampleRequest: Hashable, Identifiable {
    /// The request's identifier: opaque, as the person's is.
    let id: String
    /// The identifier of the person it's with.
    let personID: String
    /// Whether the other person made it, rather than the person using the app.
    let isIncoming: Bool
    /// What it asks for.
    let kind: SampleRequestKind
    /// Where it stands.
    var status: RequestStatus
    /// When it was made, or made again.
    var date: Date
    /// Whether it came in since the person using the app last looked.
    var isNew = false

    /// The person it's with.
    var person: SampleProfile {
        SamplePeople.person(personID)
    }
}

extension SamplePeople {
    /// The requests between the person using the app and the sample's people at `now`: four received, two of them
    /// new and one of each kind; three sent, one waiting, one declined and one run out; and two accepted, one each
    /// way.
    static func requests(at now: Date) -> [SampleRequest] {
        let hour: TimeInterval = 3_600
        let day = 24 * hour
        return [
            SampleRequest(id: "rq1", personID: "u102", isIncoming: true, kind: .interest, status: .received,
                          date: now.addingTimeInterval(-2 * hour), isNew: true),
            SampleRequest(id: "rq2", personID: "u105", isIncoming: true, kind: .photos, status: .received,
                          date: now.addingTimeInterval(-5 * hour), isNew: true),
            SampleRequest(id: "rq3", personID: "u106", isIncoming: true, kind: .horoscope, status: .received,
                          date: now.addingTimeInterval(-26 * hour)),
            SampleRequest(id: "rq4", personID: "u109", isIncoming: true, kind: .contact, status: .received,
                          date: now.addingTimeInterval(-3 * day)),
            SampleRequest(id: "rq5", personID: "u101", isIncoming: false, kind: .interest, status: .sent,
                          date: now.addingTimeInterval(-1 * day)),
            SampleRequest(id: "rq6", personID: "u107", isIncoming: false, kind: .photos, status: .declined,
                          date: now.addingTimeInterval(-4 * day)),
            SampleRequest(id: "rq7", personID: "u104", isIncoming: false, kind: .interest, status: .expired,
                          date: now.addingTimeInterval(-8 * day)),
            SampleRequest(id: "rq8", personID: "u103", isIncoming: false, kind: .interest, status: .accepted,
                          date: now.addingTimeInterval(-2 * day)),
            SampleRequest(id: "rq9", personID: "u110", isIncoming: true, kind: .contact, status: .accepted,
                          date: now.addingTimeInterval(-6 * day))
        ]
    }
}
