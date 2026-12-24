import Foundation
import NamusKitUI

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

    /// What sending the request is called, in the app's words, wherever it's offered: on the profile's bar or a
    /// gated section, and on a row whose request ran out, so one act keeps one name.
    var sendTitle: String {
        switch self {
        case .interest: "Send Interest"
        case .photos: "Request Photos"
        case .contact: "Request Contact Details"
        case .horoscope: "Request Horoscope"
        }
    }
}

/// One request between the person using the app and one of the sample's people: who it's with, who made it, what it
/// asks for, where it stands, when it was made, and whether the person using the app has seen it yet.
///
/// The one owner of a request's rules: every answer, withdrawal and send goes through ``perform(_:at:)``, whoever
/// keeps the request, the requests page's inbox or a profile opened on its own.
struct SampleRequest: Hashable, Identifiable {
    /// How long a request waits for an answer before it runs out: six days.
    static let lifetime: TimeInterval = 6 * 86_400

    /// The request's identifier: opaque, as the person's is.
    let id: String
    /// The identifier of the person it's with.
    let personID: String
    /// Whether the other person made it, rather than the person using the app.
    private(set) var isIncoming: Bool
    /// What it asks for.
    let kind: SampleRequestKind
    /// Where it stands.
    private(set) var status: RequestStatus
    /// When it was made, or made again.
    private(set) var date: Date
    /// Whether it came in since the person using the app last looked.
    var isNew = false

    /// A request with the person with the identifier `personID`, which they made where it's `isIncoming`, asking for
    /// `kind`, standing at `status` since `date`; `isNew` where it came in since the person using the app last looked.
    init(
        id: String,
        personID: String,
        isIncoming: Bool,
        kind: SampleRequestKind,
        status: RequestStatus,
        date: Date,
        isNew: Bool = false
    ) {
        self.id = id
        self.personID = personID
        self.isIncoming = isIncoming
        self.kind = kind
        self.status = status
        self.date = date
        self.isNew = isNew
    }

    /// The person it's with.
    var person: SampleProfile {
        SamplePeople.person(personID)
    }

    /// When it runs out, while it waits for an answer: six days after it was made; nil otherwise.
    var expiresAt: Date? {
        [.sent, .received].contains(status) ? date.addingTimeInterval(Self.lifetime) : nil
    }

    /// Performs `action` at `now`, where it applies to the request as it stands: sending starts it from the person
    /// using the app, now; accepting or declining answers it and marks it seen; withdrawing takes it back; a reminder
    /// leaves it as it is.
    mutating func perform(_ action: RequestAction, at now: Date) {
        guard action.applies(to: status) else { return }
        switch action {
        case .send:
            status = .sent
            date = now
            isIncoming = false
        case .accept:
            status = .accepted
            isNew = false
        case .decline:
            status = .declined
            isNew = false
        case .cancel:
            status = .notSent
        case .remind:
            break
        }
    }

    /// The interest between the person using the app and the person with the identifier `personID` before either sent
    /// one, at `now`: what a profile shows where there's none.
    static func interest(notSentTo personID: String, at now: Date) -> SampleRequest {
        SampleRequest(
            id: "interest-\(personID)",
            personID: personID,
            isIncoming: false,
            kind: .interest,
            status: .notSent,
            date: now
        )
    }

    /// The interest between the person using the app and the person with the identifier `personID` in `state`, at
    /// `now`: sent now; received a day ago, five days from running out; accepted; declined; run out; and none sent in
    /// the states that are about the profile, not the interest.
    static func interest(_ state: ProfileDetailState, with personID: String, at now: Date) -> SampleRequest {
        let day: TimeInterval = 86_400
        func made(_ status: RequestStatus, incoming: Bool, daysAgo: Double) -> SampleRequest {
            SampleRequest(
                id: "interest-\(personID)",
                personID: personID,
                isIncoming: incoming,
                kind: .interest,
                status: status,
                date: now.addingTimeInterval(-daysAgo * day)
            )
        }
        return switch state {
        case .sent: made(.sent, incoming: false, daysAgo: 0)
        case .received: made(.received, incoming: true, daysAgo: 1)
        case .accepted, .noContactViews: made(.accepted, incoming: true, daysAgo: 2)
        case .declined: made(.declined, incoming: false, daysAgo: 3)
        case .expired: made(.expired, incoming: false, daysAgo: 8)
        case .notSent, .blocked, .failed, .loading: interest(notSentTo: personID, at: now)
        }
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

    /// The interest between the person using the app and the person with the identifier `personID`, as the sample's
    /// requests have it at `now`, either way; one not sent where they have none. Where a profile opens on its own,
    /// with no inbox to keep requests, it starts from this.
    static func interest(with personID: String, at now: Date) -> SampleRequest {
        requests(at: now).first { $0.personID == personID && $0.kind == .interest }
            ?? .interest(notSentTo: personID, at: now)
    }
}
