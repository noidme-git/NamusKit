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
    /// Asha, online and 3 km away.
    static let around = ProfileSummary(
        id: "p1",
        name: "Asha",
        age: 29,
        distance: Measurement(value: 3, unit: .kilometers),
        presence: .online
    )
    /// Monday, 30 November 2026.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    static let upgrade = Text(verbatim: "Upgrade to see who liked you")
    private typealias Look = ProfileTileLook
    private typealias Written = LogCoverageTests.Written

    @Test("The picture is the first photo where it's visible; a hidden profile or photo a lock; none a placeholder")
    func photo() {
        #expect(Look.photo(of: Self.asha, access: .unlocked) == .visible(Self.photo))
        #expect(Look.photo(of: Self.asha, access: .locked) == .concealed(preview: nil), "never the photo itself")
        #expect(Look.photo(of: Self.asha, access: .requested) == .concealed(preview: nil), "asked for, still hidden")
        let locked = ProfileSummary(id: "p2", name: "Ravi", photos: [.concealed(id: "first", preview: Self.blurred)])
        #expect(Look.photo(of: locked, access: .unlocked) == .concealed(preview: Self.blurred))
        #expect(Look.photo(of: locked, access: .locked) == .concealed(preview: Self.blurred))
        #expect(Look.photo(of: ProfileSummary(id: "p3", name: "Meera"), access: .unlocked) == .none)
        #expect(Look.photo(of: ProfileSummary(id: "p3", name: "Meera"), access: .locked) == .concealed(preview: nil))
    }

    /// A hidden tile said only "Hidden profile": an app couldn't say why, or offer a way to see the person.
    @Test("A hidden profile is a gate: the app's reason in the person's place, then its way forward, never the name")
    func hidden() {
        let tile = ProfileTile(
            Self.asha,
            isNew: true,
            access: .locked,
            reason: .plan,
            message: Self.upgrade,
            requestTitle: Text(verbatim: "See plans"),
            onRequest: {},
            onOpen: {}
        )
        let applied = AppliedAccessibilityReading.values(in: tile.frame(width: 180))
        #expect(applied.contains(GatedContentLook.accessibility), "the gate holds the reason and its button")
        #expect(applied.contains(GatedContentLook.messageAccessibility(Self.upgrade)))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility), "the way forward, as a button")
        #expect(applied.contains(Look.hiddenAccessibility), "a group, so New is read first in it")
        #expect(applied.contains(Look.newBadgeAccessibility), "New, read first")
    }

    @Test("A hidden tile draws nothing of who it is: two people's hidden tiles look the same")
    func hiddenNeverShowsWho() throws {
        func drawn(_ name: String) throws -> ScriptDrawing.Drawn {
            let person = ProfileSummary(id: name, name: name, age: 29, verifications: [.photo])
            return try ScriptDrawing.draw(ProfileTile(person, access: .locked) {}, textSize: .large, width: 180)
        }
        #expect(!ScriptDrawing.differ(try drawn("Asha"), try drawn("Ravi")), "never the name, the age or the checks")
        let shown = try ScriptDrawing.draw(ProfileTile(Self.asha) {}, textSize: .large, width: 180)
        #expect(ScriptDrawing.differ(shown, try drawn("Asha")), "the hidden tile isn't the shown one")
    }

    @Test("Without the app's words a hidden tile says Hidden profile, with no way forward where the app gives none")
    func hiddenByDefault() {
        let tile = ProfileTile(Self.asha, access: .locked) {}
        let applied = AppliedAccessibilityReading.values(in: tile.frame(width: 180))
        #expect(applied.contains { AccessibilityWords($0).label == "Hidden profile" })
        #expect(!applied.contains(ButtonChromeLook.labelAccessibility), "no button")
        let shown = AppliedAccessibilityReading.values(in: ProfileTile(Self.asha) {}.frame(width: 180))
        #expect(!shown.contains(GatedContentLook.accessibility), "a shown tile is the card's one button")
    }

    /// The tile showed neither whether the person is around nor how far, and a time-limited pick couldn't say how
    /// long it stays.
    @Test("A shown tile says whether the person is around, how far they are, and the time left where it has one")
    func presenceDistanceAndTimeLeft() throws {
        func isDistance(_ value: ViewAccessibility) -> Bool {
            AccessibilityWords(value).label?.hasSuffix("away") == true
        }
        func isTimeLeft(_ value: ViewAccessibility) -> Bool {
            AccessibilityWords(value).label == "Time left"
        }
        let tile = ProfileTile(Self.around, expiresAt: Self.moment) {}
        let applied = AppliedAccessibilityReading.values(in: tile.frame(width: 180))
        #expect(applied.contains(where: isDistance), "how far")
        #expect(applied.contains(where: isTimeLeft), "the time left")
        let plain = AppliedAccessibilityReading.values(in: ProfileTile(ProfileSummary(id: "p2", name: "Ravi")) {})
        #expect(!plain.contains(where: isDistance))
        #expect(!plain.contains(where: isTimeLeft))
        // "Online" after its dot: the same tile with the presence hidden draws differently.
        var unshared = Self.around
        unshared.presence = .hidden
        let online = try ScriptDrawing.draw(ProfileTile(Self.around) {}, textSize: .large, width: 180)
        let away = try ScriptDrawing.draw(ProfileTile(unshared) {}, textSize: .large, width: 180)
        #expect(ScriptDrawing.differ(online, away))
        let hidden = ProfileTile(Self.around, expiresAt: Self.moment, access: .locked) {}
        let hiddenApplied = AppliedAccessibilityReading.values(in: hidden.frame(width: 180))
        #expect(!hiddenApplied.contains(where: isDistance), "never on a hidden tile")
        #expect(!hiddenApplied.contains(where: isTimeLeft))
    }

    @Test("Details show under the photo where there's a presence, a distance, a highlight or a time left")
    func details() {
        #expect(Look.showsDetails(of: Self.asha, expiresAt: nil), "a highlight")
        #expect(Look.showsDetails(of: Self.around, expiresAt: nil), "the presence and distance")
        let plain = ProfileSummary(id: "p2", name: "Ravi")
        #expect(Look.showsDetails(of: plain, expiresAt: Self.moment), "a time left")
        #expect(!Look.showsDetails(of: plain, expiresAt: nil), "no empty band under the photo")
    }

    /// The photo kept its own Retry button inside the tile's button: a tap meant to open the profile retried, and
    /// VoiceOver met a button inside a button.
    @Test("A photo that fails is the failed placeholder alone, so the tile keeps every tap; Try Again loads it again")
    func failedPhoto() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        let drawn = DrawnAccessibility(ProfileTile(Self.asha) {}.frame(width: 180).imageLoader(loader).log(log.log))
        let failed = Look.accessibility(photo: LoadedImageReading(.failed, of: Self.photo, hasLoader: true))
        // The load runs in the photo's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the tile hears its photo failed")
        #expect(AccessibilityWords(failed).actionNames == ["Try Again"])
        #expect(drawn.applied.contains(ImagePlaceholder.Reason.failed.accessibility(label: nil)), "the placeholder")
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "no button inside the tile's")
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the photo again")
        #expect(log.written.filter { $0.level == .info } == [Written(.info, "retryTapped")])
        let loading = Look.accessibility(photo: LoadedImageReading(.loading, of: Self.photo, hasLoader: true))
        #expect(AccessibilityWords(loading).actionNames.isEmpty, "Try Again only once it failed")
    }

    @Test("Its words are the kit's: Hidden profile, New, and Expired once a pick's time is up")
    func words() {
        #expect(String(localized: Look.hiddenWords) == "Hidden profile")
        #expect(String(localized: Look.newWords) == "New")
        #expect(String(localized: Look.expiredWords) == "Expired")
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
            ProfileTile(Self.around, isNew: true, expiresAt: Self.moment) {}.frame(width: 180).padding(20),
            width: 220,
            height: 420,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            ProfileTile(Self.asha, access: .locked, message: Self.upgrade) {}.frame(width: 180).padding(20),
            width: 220,
            height: 420,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A name, a highlight and the distance in each script show inside the tile on a narrow phone, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let profile = ProfileSummary(
            id: "p4",
            name: sample.title,
            age: 31,
            highlights: [Highlight(Text(verbatim: sample.label))],
            distance: Measurement(value: 7, unit: .kilometers),
            presence: .recentlyActive
        )
        try ComponentScripts.expectNativeDigits(
            ProfileTile(profile) {},
            sample: sample,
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
