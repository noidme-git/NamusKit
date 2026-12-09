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
        #expect(AvatarColors.initials(from: name) == initials)
    }

    @Test("A name without letters, digits or emoji has no initials", arguments: ["", "   ", "--", "(.)", "!!"])
    func noInitials(name: String) {
        #expect(AvatarColors.initials(from: name).isEmpty)
    }

    /// FNV-1a 64-bit values, worked out independently: "" is the offset basis 0xCBF29CE484222325.
    @Test("A seed's hue is FNV-1a modulo 360, the same on every device", arguments: [
        ("", 77), ("a", 196), ("Ada Lovelace", 166), ("user-42", 99)
    ] as [(String, Int)])
    func knownHues(seed: String, hue: Int) {
        #expect(AvatarColors.hue(for: seed) == hue)
    }

    @Test("Seeds spread across the colour wheel")
    func huesSpread() {
        let hues = Set((0..<1000).map { AvatarColors.hue(for: "user-\($0)") })
        #expect(hues.count > 300)
        #expect(hues.allSatisfy { $0 >= 0 && $0 < 360 })
    }

    @Test("Initials read on their circle at every hue", arguments: Appearance.allCases)
    func initialsRead(appearance: Appearance) {
        let requirement: ContrastRequirement = appearance.contrast == .increased ? .enhancedText : .text
        for hue in 0..<360 {
            let colors = AvatarColorTable.colors(hue: hue, in: appearance)
            let ratio = colors.foreground.contrastRatio(with: colors.background)
            #expect(requirement.isMet(by: ratio), "hue \(hue): \(colors.foreground) on \(colors.background)")
        }
    }

    @Test("Dark circles are darker than light ones, and initials take the circle's hue")
    func circlesFollowTheAppearance() {
        for hue in stride(from: 0.0, to: 360.0, by: 30.0) {
            let light = AvatarColors(hue: hue, appearance: .light)
            let dark = AvatarColors(hue: hue, appearance: .dark)
            #expect(dark.background.relativeLuminance < light.background.relativeLuminance)
            let distance = AccentSweep.hueDistance(OKLCH(light.foreground).hue, OKLCH(light.background).hue)
            #expect(distance < 0.35, "hue \(hue)")
        }
    }

    /// An avatar's body looks its colours up instead of searching for them each time it runs.
    @Test("The tables hold the colours the search finds, for every hue", arguments: Appearance.allCases)
    func tablesMatchTheSearch(appearance: Appearance) {
        for hue in 0..<360 {
            let searched = AvatarColors(hue: Double(hue), appearance: appearance)
            #expect(AvatarColorTable.colors(hue: hue, in: appearance) == searched, "hue \(hue)")
        }
    }

    @Test("A seed's colours are the same every time")
    func stable() {
        let colors = AvatarColors(seed: "Ada Lovelace", appearance: .light)
        #expect(colors == AvatarColors(seed: "Ada Lovelace", appearance: .light))
        #expect(colors == AvatarColors(hue: 166, appearance: .light))
    }

    @Test("The sizes run from beside text to the top of a profile, and any diameter is a size")
    func sizes() {
        let sizes: [AvatarSize] = [.small, .medium, .large, .extraLarge]
        #expect(sizes.map(\.diameter) == [28, 40, 56, 88])
        #expect(AvatarSize(diameter: 72).diameter == 72)
        #expect(AvatarSize(diameter: 40) == .medium)
    }
}
