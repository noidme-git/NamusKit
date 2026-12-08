import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import Testing

/// One way a request going one direction might end, and whether it can.
struct Transition: Sendable, CustomTestStringConvertible {
    let direction: ContactRequest.Direction
    let resolution: ContactRequest.Resolution
    let isAllowed: Bool

    init(_ direction: ContactRequest.Direction, _ resolution: ContactRequest.Resolution, _ isAllowed: Bool) {
        self.direction = direction
        self.resolution = resolution
        self.isAllowed = isAllowed
    }

    var testDescription: String {
        "\(direction) \(isAllowed ? "can" : "can't") end as \(resolution)"
    }
}

struct ContactRequestTests {
    /// Every way a request can end, for each direction: whether it can end that way.
    static let transitions = [
        Transition(.incoming, .accepted, true),
        Transition(.incoming, .declined, true),
        Transition(.incoming, .blocked, true),
        Transition(.incoming, .cancelled, false),
        Transition(.incoming, .expired, true),
        Transition(.incoming, .replaced, true),
        Transition(.incoming, .dropped, true),
        Transition(.outgoing, .accepted, true),
        Transition(.outgoing, .declined, false),
        Transition(.outgoing, .blocked, true),
        Transition(.outgoing, .cancelled, true),
        Transition(.outgoing, .expired, true),
        Transition(.outgoing, .replaced, true),
        Transition(.outgoing, .dropped, false)
    ]

    func request(_ direction: ContactRequest.Direction) -> ContactRequest {
        ContactRequest(
            direction: direction,
            publicIdentity: Identity().publicIdentity,
            profile: Profile(name: "Ada"),
            date: Date(timeIntervalSince1970: 1_800_000_000),
            invite: nil,
            messageID: UUID(),
            sentDate: Date(timeIntervalSince1970: 1_800_000_000),
            verifiesContact: false
        )
    }

    @Test("Each direction ends only the ways it can", arguments: transitions)
    func canEnd(_ transition: Transition) {
        #expect(request(transition.direction).canEnd(as: transition.resolution) == transition.isAllowed)
    }

    @Test("The table covers every way a request can end, both ways")
    func tableIsComplete() {
        for resolution in ContactRequest.Resolution.allCases {
            for direction in [ContactRequest.Direction.incoming, .outgoing] {
                #expect(Self.transitions.contains { $0.direction == direction && $0.resolution == resolution })
            }
        }
    }

    @Test("Only the person asked declines, and only the person asking cancels")
    func whoCanEndHow() {
        #expect(request(.incoming).canEnd(as: .declined))
        #expect(request(.outgoing).canEnd(as: .declined) == false)
        #expect(request(.outgoing).canEnd(as: .cancelled))
        #expect(request(.incoming).canEnd(as: .cancelled) == false)
    }

    @Test("A request's ID is the other person's")
    func idIsTheOtherPersons() {
        let request = request(.incoming)
        #expect(request.id == request.publicIdentity.fingerprint)
    }

    @Test("Making a request's contact verified keeps everything else")
    func makingVerified() {
        let request = request(.outgoing)
        let verifying = request.makingVerifiedContact()
        #expect(verifying.verifiesContact)
        #expect(verifying.messageID == request.messageID)
        #expect(verifying.id == request.id)
        #expect(verifying.sentDate == request.sentDate)
    }
}
