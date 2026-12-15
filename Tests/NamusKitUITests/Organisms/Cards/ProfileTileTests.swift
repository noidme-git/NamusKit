import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ProfileTileTests {
    static let photo = ImageReference(id: "photo")
    static let blurred = ImageReference(id: "blurred")
    static let asha = ProfileSummary(
        id: "p1",
        name: "Asha",
        age: 29,
        photos: [.visible(id: "first", image: photo)],
        verifications: [.photo],
        highlights: [Highlight(Text(verbatim: "Liked you"), systemImage: "heart")]
    )
    private typealias Look = ProfileTileLook
    private typealias Written = LogCoverageTests.Written

    @Test("The picture is the first photo where it's visible; a hidden profile or photo a lock; none a placeholder")
    func photo() {
        #expect(Look.photo(of: Self.asha, isConcealed: false) == .visible(Self.photo))
        #expect(Look.photo(of: Self.asha, isConcealed: true) == .concealed(preview: nil), "never the photo itself")
        let locked = ProfileSummary(id: "p2", name: "Ravi", photos: [.concealed(id: "first", preview: Self.blurred)])
        #expect(Look.photo(of: locked, isConcealed: false) == .concealed(preview: Self.blurred))
        #expect(Look.photo(of: locked, isConcealed: true) == .concealed(preview: Self.blurred))
        #expect(Look.photo(of: ProfileSummary(id: "p3", name: "Meera"), isConcealed: false) == .none)
        #expect(Look.photo(of: ProfileSummary(id: "p3", name: "Meera"), isConcealed: true) == .concealed(preview: nil))
    }

    @Test("A hidden profile reads as Hidden profile, never its name; a new one says so")
    func accessibility() {
        let hidden = AccessibilityWords(Look.accessibility(isConcealed: true, isNew: true))
        #expect(hidden.label == "Hidden profile")
        #expect(hidden.value == "New")
        #expect(Look.accessibility(isConcealed: false, isNew: true).label == .own, "its parts, the badge first")
        #expect(Look.accessibility(isConcealed: false, isNew: false).value == nil)
        #expect(Look.newBadgeAccessibility.sortPriority > 0)
        #expect(Look.photoAccessibility == .hidden, "the name says who")
        let tile = ProfileTile(Self.asha, isNew: true) {}
        let applied = AppliedAccessibilityReading.values(in: tile.frame(width: 180))
        #expect(applied.contains(Look.newBadgeAccessibility))
        #expect(applied.contains(Look.accessibility(isConcealed: false, isNew: true)))
    }

    @Test("Its words are the kit's: Hidden profile and New")
    func words() {
        #expect(String(localized: Look.hiddenWords) == "Hidden profile")
        #expect(String(localized: Look.newWords) == "New")
    }

    @Test("A tap opens the profile, written at info with its identifier redacted")
    func opens() {
        let log = ComponentLog()
        var opened = 0
        Look.open(Self.asha.id, events: ProfileTileEvents(log: log.log)) { opened += 1 }
        #expect(opened == 1)
        #expect(log.written == [Written(.info, "opened id=<redacted>")])
    }

    @Test(
        "It draws in each direction, in every theme, shown and hidden",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around it for an elevated theme's shadow.
        try ComponentDirection.expectDraws(
            ProfileTile(Self.asha, isNew: true) {}.frame(width: 180).padding(20),
            width: 220,
            height: 360,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            ProfileTile(Self.asha, isConcealed: true) {}.frame(width: 180).padding(20),
            width: 220,
            height: 360,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A name and a highlight in each script show inside the tile on a narrow phone, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let profile = ProfileSummary(
            id: "p4",
            name: sample.title,
            age: 31,
            highlights: [Highlight(Text(verbatim: sample.label))]
        )
        try ComponentScripts.expectInside(
            ProfileTile(profile) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding, spacing and photo's shape come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ProfileTileMetrics(ProfileTileTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.spacing == theme.spacing.xxSmall)
        // Typed, since two float literals divided compare as Doubles through AnyHashable, never equal to a CGFloat.
        #expect(standard.photoAspectRatio == CGFloat(3) / 4)
        let custom = ProfileTileMetrics(ProfileTileTokens(padding: 20, photoAspectRatio: 1), in: theme)
        #expect(custom.padding == TokenSafety.length((20 * theme.density.scale).rounded()))
        #expect(custom.photoAspectRatio == 1)
        let unusable = ProfileTileMetrics(ProfileTileTokens(photoAspectRatio: -2), in: theme)
        #expect(unusable.photoAspectRatio == CGFloat(3) / 4)
    }
}
