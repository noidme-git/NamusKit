import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ListRowAccessibilityTests {
    @Test("VoiceOver reads a row as one element: its words and trailing content in turn")
    func reading() {
        #expect(ListRow<EmptyView, EmptyView>.accessibility == ViewAccessibility(element: .combined))
    }

    /// Every leading view was hidden, so a leading icon that meant something, or a control there, was lost.
    @Test("A row skips an avatar at its leading edge, whose name its title says, and reads a named icon there")
    func leadingContent() {
        let withAvatar = AppliedAccessibilityReading.values(in: ListRow(Text(verbatim: "Ada Lovelace")) {
            Avatar("Ada Lovelace")
        })
        #expect(withAvatar.contains(AvatarLook.accessibility(name: "Ada Lovelace", isNamedAround: true)))
        #expect(!withAvatar.contains(AvatarLook.accessibility(name: "Ada Lovelace")))
        let muted = Text(verbatim: "Muted")
        let withIcon = AppliedAccessibilityReading.values(in: ListRow(Text(verbatim: "Family")) {
            Icon(muted, systemImage: "bell.slash")
        })
        #expect(withIcon.contains(Icon(muted, systemImage: "bell.slash").accessibility))
        #expect(!Icon(muted, systemImage: "bell.slash").accessibility.isHidden)
        let hidden = withIcon.filter(\.isHidden)
        #expect(hidden.isEmpty, "nothing the row holds is hidden")
    }

    @Test("An avatar outside a row reads its name; inside one, or without a name, VoiceOver skips it")
    func avatarNamedAround() {
        #expect(!AvatarLook.accessibility(name: "Ada Lovelace").isHidden)
        #expect(AvatarLook.accessibility(name: "Ada Lovelace", isNamedAround: true).isHidden)
        #expect(AvatarLook.accessibility(name: "").isHidden)
    }
}
