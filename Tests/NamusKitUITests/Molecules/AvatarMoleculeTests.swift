import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AvatarMoleculeTests {
    @Test("The presence dot shows, and VoiceOver hears \"Online\", only while the person is online or composing")
    func presence() {
        for presence in [Presence.online, .composing(.text), .composing(.audio)] {
            #expect(AvatarPresenceLook.accessibility(presence).englishValue == "Online", "\(presence)")
        }
        for presence in [Presence.hidden, .recentlyActive, .lastSeen(.distantPast)] {
            #expect(AvatarPresenceLook.accessibility(presence).value == nil, "\(presence)")
        }
        #expect(AvatarPresenceLook.accessibility(.online).element == .combined, "one element with the name")
    }

    @Test("The dot is sized by the avatar: small beside text, regular in a row, large on a card or a profile")
    func dotSize() {
        #expect(AvatarPresenceLook.dotSize(forDiameter: 28) == .small)
        #expect(AvatarPresenceLook.dotSize(forDiameter: 40) == .regular)
        #expect(AvatarPresenceLook.dotSize(forDiameter: 56) == .regular)
        #expect(AvatarPresenceLook.dotSize(forDiameter: 88) == .large)
    }

    @Test(
        "The dot sits at the trailing edge, in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func dotTrails(family: Theme.Family, direction: LayoutDirection) throws {
        // A plain avatar and one with a dot differ only where the dot is drawn.
        let plain = try MoleculeDirection.draw(Avatar("Ada Lovelace", size: .large), in: family, direction: direction)
        let marked = try MoleculeDirection.draw(
            Avatar("Ada Lovelace", size: .large).presence(.online),
            in: family,
            direction: direction
        )
        let columns = (0..<plain.width).filter { column in
            (0..<plain.height).contains { row in
                plain.colour(column: column, row: row) != marked.colour(column: column, row: row)
            }
        }
        let middle = Double(plain.width) / 2
        let dot = try #require(columns.isEmpty ? nil : Double(columns.reduce(0, +)) / Double(columns.count))
        #expect(
            (dot > middle) == (direction == .leftToRight),
            "\(family), \(direction): dot at \(dot) of \(plain.width)"
        )
    }

    @Test("The edit button is \"Edit photo\", which Voice Control also answers to as \"Change photo\"")
    func editButton() {
        let button = IconButton(
            title: AvatarEditableLook.editName,
            otherNames: [AvatarEditableLook.otherEditName],
            systemImage: AvatarEditableLook.systemImage,
            style: .primary,
            role: nil
        ) {}
        #expect(button.accessibility.spokenGivenLabel == "Edit photo")
        #expect(button.accessibility.inputLabels.map(\.spokenEnglish) == ["Edit photo", "Change photo"])
        #expect(AvatarEditableLook.accessibility.element == .container, "the picture and the button each read")
    }

    @Test("The edit button grows with the avatar it's on")
    func editButtonSize() {
        #expect(AvatarEditableLook.controlSize(for: .small) == .mini)
        #expect(AvatarEditableLook.controlSize(for: .large) == .small)
        #expect(AvatarEditableLook.controlSize(for: .extraLarge) == .regular)
    }

    @Test("A ring of updates reads the segmented ring's words; progress reads its share, rounded down, within 0 and 1")
    func ring() {
        #expect(AvatarRingLook.accessibility(.segments(seen: [true, false])).element == .combined)
        #expect(AvatarRingLook.accessibility(.segments(seen: [true, false])).value == nil)
        #expect(AvatarRingLook.accessibility(.progress(0.479, tone: .warning)).value?.spokenEnglish == "47%")
        #expect(AvatarRingLook.shownFraction(1.5) == 1)
        #expect(AvatarRingLook.shownFraction(-1) == 0)
        #expect(AvatarRingLook.shownFraction(.nan) == 0)
    }

    @Test(
        "An avatar with its dot, button or ring draws inside its frame in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let avatars = HStack {
            Avatar("Ada Lovelace").presence(.online)
            Avatar("Ada Lovelace", size: .large).editable {}
            Avatar("Ada Lovelace").ring(.progress(0.4, tone: .warning))
        }
        try MoleculeDirection.expectDraws(avatars, width: 240, height: 80, family: family, direction: direction)
    }
}
