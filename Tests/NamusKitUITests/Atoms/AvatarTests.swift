import SwiftUI
import Testing
@testable import NamusKitUI

struct AvatarTests {
    @Test("Initials are the first letters of the first two words, in upper case", arguments: [
        ("Ada Lovelace", "AL"),
        ("ada lovelace", "AL"),
        ("Ada", "A"),
        ("Ada Augusta King Lovelace", "AA"),
        ("  Ada   Lovelace  ", "AL"),
        ("jean-luc picard", "JL"),
        ("john.doe", "JD"),
        ("user_42", "U4"),
        ("(Ada) Lovelace", "AL"),
        ("123 Main Street", "1M"),
        ("Émile Zola", "ÉZ"),
        ("山田太郎", "山"),
        ("राम कुमार", "राकु"),
        ("😀 Party", "😀P"),
        ("👩‍💻 Team", "👩‍💻T")
    ])
    func initials(name: String, initials: String) {
        #expect(AvatarLook.initials(from: name) == initials)
    }

    @Test("A name without letters, digits or emoji has no initials", arguments: ["", "   ", "--", "(.)", "!!"])
    func noInitials(name: String) {
        #expect(AvatarLook.initials(from: name).isEmpty)
    }

    @Test("VoiceOver reads an avatar as one element, its name, as an image, never its initials")
    @MainActor
    func accessibility() {
        let named = AvatarLook.accessibility(name: "Ada Lovelace")
        #expect(named.label == .text(Text(verbatim: "Ada Lovelace")))
        #expect(named.element == .ignoringParts)
        #expect(named.traits == .isImage)
        #expect(!named.isHidden)
        #expect(!named.isControl)
    }

    @Test("An avatar without a name is decoration, which VoiceOver skips")
    func unnamedIsHidden() {
        #expect(AvatarLook.accessibility(name: "").isHidden)
    }

    @Test("The initials fill the circle without touching its edge, and shrink before they're cut")
    func initialsFit() {
        #expect(AvatarLook.initialsScale + 2 * AvatarLook.initialsInset < 1)
        #expect(AvatarLook.symbolScale < 1)
        #expect(AvatarLook.minimumInitialsScale > 0 && AvatarLook.minimumInitialsScale < 1)
    }

    @Test("The sizes run from beside text to the top of a profile, and any diameter is a size")
    func sizes() {
        let sizes: [AvatarSize] = [.small, .medium, .large, .extraLarge]
        #expect(sizes.map(\.diameter) == [28, 40, 56, 88])
        #expect(AvatarSize(diameter: 72).diameter == 72)
        #expect(AvatarSize(diameter: 40) == .medium)
    }
}
