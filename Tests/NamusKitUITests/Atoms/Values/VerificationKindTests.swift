import SwiftUI
import Testing
@testable import NamusKitUI

struct VerificationKindTests {
    @Test("The kit's own kinds have fixed identifiers")
    func builtInIdentifiers() {
        let kinds: [VerificationKind] = [.identity, .photo, .phone, .email, .purchase, .seller]
        #expect(kinds.map(\.id) == ["identity", "photo", "phone", "email", "purchase", "seller"])
    }

    @Test("A custom kind keeps its identifier when its words or symbol change, but the change counts")
    func customByIdentifier() {
        let background = VerificationKind.custom(id: "background", title: Text("Checked"), systemImage: "shield")
        let renamed = VerificationKind.custom(id: "background", title: Text("Vetted"), systemImage: "shield")
        let resymbolled = VerificationKind.custom(
            id: "background", title: Text("Checked"), systemImage: "checkmark.shield"
        )
        let address = VerificationKind.custom(id: "address", title: Text("Address checked"), systemImage: "house")
        #expect(background == .custom(id: "background", title: Text("Checked"), systemImage: "shield"))
        #expect(background != renamed)
        #expect(background != resymbolled)
        #expect(background.id == renamed.id)
        #expect(background.id == resymbolled.id)
        #expect(background != address)
        #expect(background.id == "background")
        #expect(Set([background, renamed, address, .photo]).count == 4)
    }

    @Test("A custom kind with a built-in kind's identifier is still another kind")
    func customNeverBuiltIn() {
        let photo = VerificationKind.custom(id: "photo", title: Text("Photo"), systemImage: "camera")
        #expect(photo != .photo)
        #expect(photo.id == VerificationKind.photo.id)
    }

    @Test("Equal kinds hash alike")
    func equalKindsHashAlike() {
        let background = VerificationKind.custom(id: "background", title: Text("Checked"), systemImage: "shield")
        let again = VerificationKind.custom(id: "background", title: Text("Checked"), systemImage: "shield")
        #expect(background.hashValue == again.hashValue)
        #expect(VerificationKind.phone.hashValue == VerificationKind.phone.hashValue)
    }
}
