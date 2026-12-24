import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AvatarOrganismTests {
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
        // The ring's words were dropped: an explicit "Online" replaced what the combined ring read.
        let updates = DecoratedAvatarLook.accessibility(presence: .online, ring: .segments(seen: [false]))
        #expect(updates.value?.spokenEnglish == "1 new, Online", "the ring's new updates, then the dot")
        let allSeen = DecoratedAvatarLook.accessibility(presence: .online, ring: .segments(seen: [true, true]))
        #expect(allSeen.value?.spokenEnglish == "All seen, Online")
        let noUpdates = DecoratedAvatarLook.accessibility(presence: .online, ring: .segments(seen: []))
        #expect(noUpdates.englishValue == "Online", "a ring of no updates says nothing")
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
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func dotTrails(family: Theme.Family, direction: LayoutDirection) throws {
        // A plain avatar and one with a dot differ only where the dot is drawn.
        let plain = try ComponentDirection.draw(Avatar("Ada Lovelace", size: .large), in: family, direction: direction)
        let marked = try ComponentDirection.draw(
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
        #expect(updates.value?.spokenEnglish == "1 new")
        let seen = DecoratedAvatarLook.accessibility(presence: nil, ring: .segments(seen: [true]))
        #expect(seen.value?.spokenEnglish == "All seen")
        #expect(DecoratedAvatarLook.accessibility(presence: nil, ring: .segments(seen: [])).value == nil)
        let progress = DecoratedAvatarLook.accessibility(presence: nil, ring: .progress(0.479, tone: .warning))
        #expect(progress.value?.spokenEnglish == "47%")
        #expect(AvatarRingLook.shownFraction(1.5) == 1)
        #expect(AvatarRingLook.shownFraction(-1) == 0)
        #expect(AvatarRingLook.shownFraction(.nan) == 0)
    }

    @Test(
        "An avatar with its dot, button or ring draws inside its frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let avatars = HStack {
            Avatar("Ada Lovelace").presence(.online)
            Avatar("Ada Lovelace", size: .large).editable {}
            Avatar("Ada Lovelace").ring(.progress(0.4, tone: .warning))
            Avatar("Ada Lovelace").ring(.segments(seen: [true])).presence(.online)
        }
        try ComponentDirection.expectDraws(avatars, width: 300, height: 80, family: family, direction: direction)
    }

    @Test(
        "The room for a ring of updates is its widest arc, however Differentiate Without Color thickens new arcs",
        arguments: Theme.Family.allCases
    )
    func ringRoom(family: Theme.Family) {
        for emphasized in [Theme.BorderWidth.thin, .thick] {
            var borders = family.theme.borders
            borders.emphasized = emphasized
            for differentiates in [false, true] {
                let room = AvatarRingLook.widestThickness(
                    of: .segments(seen: [false]),
                    borders: borders,
                    differentiatesWithoutColor: differentiates
                )
                for isSeen in [false, true] {
                    let arc = SegmentedRingLook.thickness(
                        isSeen: isSeen,
                        borders: borders,
                        differentiatesWithoutColor: differentiates
                    )
                    #expect(arc <= room, "\(family), \(emphasized), without colour: \(differentiates)")
                }
            }
            let progress = AvatarRingLook.widestThickness(
                of: .progress(0.4, tone: .warning),
                borders: borders,
                differentiatesWithoutColor: true
            )
            #expect(progress == borders.emphasized)
        }
    }

    /// The room was the emphasized edge, so where that's thin the thick new arcs ate the gap by a point.
    @Test(
        "With Differentiate Without Color, a ring's new arcs keep the same gap from the picture as without",
        arguments: Theme.Family.allCases
    )
    func ringKeepsItsGap(family: Theme.Family) throws {
        var theme = family.theme
        theme.borders.emphasized = .thin
        let plain = try ringInnerEdge(theme: theme, forced: [])
        let withoutColour = try ringInnerEdge(theme: theme, forced: .differentiatesWithoutColor)
        #expect(abs(plain - withoutColour) <= 1, "\(family): \(plain) and \(withoutColour) pixels from the middle")
    }

    /// How many pixels in from the middle of a large avatar the inner edge of its ring of one new update is, on the
    /// middle row's leading side, drawn in `theme` at two pixels a point with `forced` on.
    private func ringInnerEdge(theme: Theme, forced: ForcedAccessibility) throws -> Int {
        func draw(_ seen: [Bool]) throws -> Pixels {
            let view = Avatar("Ada Lovelace", size: .large)
                .ring(.segments(seen: seen))
                .forcingAccessibility(forced)
                .padding(8)
                .theme(theme)
                .environment(\.colorScheme, .light)
                .environment(\._accessibilityReduceTransparency, true)
            let image = try #require(OffscreenDrawing.image(of: view, scale: 2))
            return try #require(Pixels(image))
        }
        // A ring of no updates draws nothing in the same room, so the two differ only where the arc is drawn.
        let ring = try draw([false])
        let bare = try draw([])
        try #require(ring.width == bare.width && ring.height == bare.height)
        let row = ring.height / 2
        let middle = ring.width / 2
        let arc = (0..<middle).filter { column in
            ring.colour(column: column, row: row) != bare.colour(column: column, row: row)
        }
        let inner = try #require(arc.max(), "the ring draws")
        return middle - inner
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
            try ComponentScripts.expectInside(avatar, textSize: textSize, width: ComponentScripts.narrowWidth)
        }
    }
}
