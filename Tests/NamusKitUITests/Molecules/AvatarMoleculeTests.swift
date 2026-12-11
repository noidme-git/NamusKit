import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AvatarMoleculeTests {
    @Test("The presence dot shows, and VoiceOver hears \"Online\", only while the person is online or composing")
    func presence() {
        for presence in [Presence.online, .composing(.text), .composing(.audio)] {
            let reading = DecoratedAvatarLook.accessibility(presence: presence, ring: nil)
            #expect(reading.englishValue == "Online", "\(presence)")
        }
        for presence in [Presence.hidden, .recentlyActive, .lastSeen(.distantPast)] {
            #expect(DecoratedAvatarLook.accessibility(presence: presence, ring: nil).value == nil, "\(presence)")
        }
        let online = DecoratedAvatarLook.accessibility(presence: .online, ring: nil)
        #expect(online.element == .combined, "one element with the name")
    }

    @Test("The dot is sized by the avatar's named size, never its text-scaled diameter, so it grows only once")
    func dotSize() {
        #expect(AvatarPresenceLook.dotSize(for: .small) == .small)
        #expect(AvatarPresenceLook.dotSize(for: .medium) == .regular)
        #expect(AvatarPresenceLook.dotSize(for: .large) == .regular)
        #expect(AvatarPresenceLook.dotSize(for: .extraLarge) == .large)
        #expect(AvatarPresenceLook.dotSize(for: .custom(diameter: 30)) == .small, "a custom size goes by the nearest")
        #expect(AvatarPresenceLook.dotSize(for: .custom(diameter: 100)) == .large)
    }

    @Test("The dot's centre sits where the circle crosses the diagonal, and the dot never past the avatar's frame")
    func dotPlace() {
        let inset = AvatarPresenceLook.centreInset(forDiameter: 100)
        #expect(abs(inset - 50 * (1 - 1 / 2.0.squareRoot())) < 0.001)
        #expect(AvatarPresenceLook.guide(dotLength: 8, centreInset: inset) == 4 + inset)
        #expect(AvatarPresenceLook.guide(dotLength: 12, centreInset: 2) == 12, "a dot wider than the inset stays in")
        #expect(AvatarPresenceLook.centreInset(forDiameter: -1) == 0)
    }

    @Test("Presence, a ring and an edit button combine in any order on one avatar, read as one element and a button")
    func combines() {
        let ring = AvatarRing.progress(0.4, tone: .warning)
        let both = DecoratedAvatarLook.accessibility(presence: .online, ring: ring)
        #expect(both.element == .combined)
        #expect(both.value?.spokenEnglish == "40%, Online", "the ring's share, then the dot")
        let updates = DecoratedAvatarLook.accessibility(presence: .online, ring: .segments(seen: [true]))
        #expect(updates.englishValue == "Online", "the segmented ring's own words join in")
        // Each method returns the same decorated avatar, so the three chain in any order.
        let chained: [DecoratedAvatar] = [
            Avatar("Ada Lovelace").presence(.online).ring(ring).editable {},
            Avatar("Ada Lovelace").ring(ring).editable {}.presence(.online),
            Avatar("Ada Lovelace").editable {}.presence(.online).ring(ring)
        ]
        #expect(chained.count == 3)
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

    @Test("The edit button the avatar draws is \"Edit photo\", which Voice Control also answers to as \"Change photo\"")
    func editButton() {
        let button = AvatarEditableLook.button(tokens: AvatarEditableTokens()) {}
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
        let updates = DecoratedAvatarLook.accessibility(presence: nil, ring: .segments(seen: [true, false]))
        #expect(updates.element == .combined)
        #expect(updates.value == nil)
        let progress = DecoratedAvatarLook.accessibility(presence: nil, ring: .progress(0.479, tone: .warning))
        #expect(progress.value?.spokenEnglish == "47%")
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
            Avatar("Ada Lovelace").ring(.segments(seen: [true])).presence(.online)
        }
        try MoleculeDirection.expectDraws(avatars, width: 300, height: 80, family: family, direction: direction)
    }

    @Test(
        "A large avatar with its dot, ring and button stays inside a narrow phone at every text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func fitsNarrowPhone(textSize: DynamicTypeSize) throws {
        let ring = AvatarRing.progress(0.4, tone: .warning)
        for avatar in [
            Avatar("Ada Lovelace", size: .extraLarge).presence(.online),
            Avatar("Ada Lovelace", size: .extraLarge).editable {},
            Avatar("Ada Lovelace", size: .extraLarge).ring(ring),
            Avatar("Ada Lovelace", size: .extraLarge).ring(ring).presence(.online).editable {}
        ] {
            try MoleculeScripts.expectInside(avatar, textSize: textSize, width: MoleculeScripts.narrowWidth)
        }
    }
}
