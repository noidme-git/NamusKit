import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import Testing

struct ContactRequestTests {
    let date = Date(timeIntervalSince1970: 1_800_000_000.5)

    func request(_ direction: ContactRequest.Direction) -> ContactRequest {
        ContactRequest(
            direction: direction,
            publicIdentity: Identity().publicIdentity,
            profile: Profile(name: "Ada"),
            date: date
        )
    }

    @Test("A request's ID is the other person's")
    func idIsTheOtherPersons() {
        let request = request(.incoming)
        #expect(request.id == request.publicIdentity.fingerprint)
    }

    @Test("A request made to show, as in a preview, has what it was given and no invite")
    func previewRequest() {
        let request = request(.outgoing)
        #expect(request.direction == .outgoing)
        #expect(request.profile.name == "Ada")
        #expect(request.date == date)
        #expect(request.invite == nil)
        #expect(request.verifiesContact == false)
        #expect(request.messageDate == Date(timeIntervalSince1970: 1_800_000_000), "messages carry whole seconds")
    }

    @Test("Making a request's contact verified keeps everything else")
    func makingVerified() {
        let request = request(.outgoing)
        let verifying = request.makingVerifiedContact()
        #expect(verifying.verifiesContact)
        #expect(verifying.messageID == request.messageID)
        #expect(verifying.id == request.id)
        #expect(verifying.messageDate == request.messageDate)
        #expect(verifying.sendDate == request.sendDate)
    }
}
