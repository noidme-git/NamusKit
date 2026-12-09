import SwiftUI
import Testing
@testable import NamusKitUI

struct VerificationKindTests {
    @Test("The kit's own kinds have fixed identifiers")
    func builtInIdentifiers() {
        let kinds: [VerificationKind] = [.identity, .photo, .phone, .email, .purchase, .seller]
        #expect(kinds.map(\.id) == ["identity", "photo", "phone", "email", "purchase", "seller"])
    }

    @Test("Custom kinds compare by their identifier, whatever their words or symbol")
    func customByIdentifier() {
        let background = VerificationKind.custom(id: "background", title: Text("Checked"), systemImage: "shield")
        let renamed = VerificationKind.custom(id: "background", title: Text("Vetted"), systemImage: "checkmark.shield")
        let address = VerificationKind.custom(id: "address", title: Text("Address checked"), systemImage: "house")
        #expect(background == renamed)
        #expect(background != address)
        #expect(background.id == "background")
        #expect(Set([background, renamed, address, .photo]).count == 3)
    }
}
