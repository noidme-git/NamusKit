import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct LinkCardTests {
    static func link(
        _ address: String = "https://example.com/guide",
        title: String? = "A guide"
    ) throws -> LinkSummary {
        let url = try #require(URL(string: address))
        let destination = try #require(LinkDestination(url: url))
        return LinkSummary(
            destination: destination,
            title: title.map { Text(verbatim: $0) },
            detail: Text(verbatim: "How to start"),
            image: ImageReference(id: "page-image")
        )
    }

    @Test("VoiceOver reads the card as one link: its title, then the host it really goes to; the host alone untitled")
    func words() throws {
        let titled = LinkCardLook.accessibility(try Self.link())
        #expect(AccessibilityWords(titled).label == "A guide")
        #expect(AccessibilityWords(titled).value == "example.com")
        #expect(titled.traits.contains(.isLink))
        #expect(titled.activation != nil)
        let untitled = LinkCardLook.accessibility(try Self.link("https://bank.example@other.example/", title: nil))
        #expect(AccessibilityWords(untitled).label == "other.example")
        #expect(untitled.value == nil)
        #expect(String(localized: LinkCardLook.removeWords) == "Remove preview")
        let applied = AppliedAccessibilityReading.values(in: LinkCard(try Self.link(), style: .compact) {})
        #expect(applied.contains(titled))
    }

    @Test("A picture that fails to load says so in the card, whose Try Again loads it again; a tap still asks to open")
    func failedPicture() async throws {
        let log = ComponentLog()
        let loader = FakeImageLoader(.failure)
        let url = try #require(URL(string: "https://example.com/guide"))
        let map = ImageReference(id: "page-map", accessibilityLabel: Text(verbatim: "A map"))
        let link = LinkSummary(
            destination: try #require(LinkDestination(url: url)),
            title: Text(verbatim: "A guide"),
            image: map
        )
        let drawn = DrawnAccessibility(LinkCard(link).imageLoader(loader).log(log.log))
        let failed = LinkCardLook.accessibility(link, picture: LoadedImageReading(.failed, of: map, hasLoader: true))
        for _ in 0..<20 where !drawn.applied.contains(failed) {
            await Task.yield()
            drawn.redraw()
        }
        try #require(drawn.applied.contains(failed), "the card reads the picture that failed")
        #expect(AccessibilityWords(failed).label == "A guide")
        #expect(AccessibilityWords(failed).value == "example.com, A map, Couldn't load")
        #expect(AccessibilityWords(failed).actionNames == ["Try Again"])
        #expect(!drawn.applied.contains(LoadedImageLook.retryAccessibility), "the card's button keeps every tap")
        let asked = loader.pixelSizes.count
        try drawn.performAction(named: "Try Again")
        for _ in 0..<20 where loader.pixelSizes.count == asked {
            await Task.yield()
            drawn.redraw()
        }
        #expect(loader.pixelSizes.count == asked + 1, "Try Again loads the picture again")
        #expect(log.written.filter { $0.level == .info } == [LogCoverageTests.Written(.info, "retryTapped")])
    }

    @Test("Opening writes the tap and goes through the openURL action around it, never naming the address")
    func opening() throws {
        let log = ComponentLog()
        var opened: [URL] = []
        let link = try Self.link()
        let recording = OpenURLAction { url in
            opened.append(url)
            return .handled
        }
        LinkCardLook.open(link, with: recording, events: LinkCardEvents(log: log.log))
        #expect(opened == [link.destination.url])
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped")])
    }

    @Test("A tap on the card asks before the link opens: the app's openURL isn't reached until the person chooses")
    func asksFirst() throws {
        let log = ComponentLog()
        var opened: [URL] = []
        let card = LinkCard(try Self.link())
            .log(log.log)
            .environment(\.openURL, OpenURLAction { opened.append($0); return .handled })
        try DrawnAccessibility(card).activate()
        #expect(opened.isEmpty)
        // The card's picture writes its own loads, under its own category.
        let categories = [LinkCardEvents.category, LinkConfirmationEvents.category]
        let written = log.sink.entries.filter { categories.contains($0.category) }.map(LogCoverageTests.Written.init)
        #expect(written == [
            LogCoverageTests.Written(.info, "tapped"),
            LogCoverageTests.Written(.notice, "asked punycode=false userInfo=false")
        ])
    }

    /// A card with no title or picture, for `host`, drawn 200 points wide: far narrower than the host.
    static func hostOnly(_ host: String) throws -> ScriptDrawing.Drawn {
        let url = try #require(URL(string: "https://\(host)/"))
        let destination = try #require(LinkDestination(url: url))
        return try ScriptDrawing.draw(LinkCard(LinkSummary(destination: destination)), textSize: .large, width: 200)
    }

    /// The host is the card's only proof of where the link goes, and its end names the site: cut at its end, a
    /// look-alike's host read as the bank's.
    @Test("A host too long for the card keeps its end, the site it names, and loses its start")
    func hostKeepsItsEnd() throws {
        #expect(LinkCardLook.hostTruncation == .head)
        let host = "accounts.example-bank.com.session-check.attacker.example"
        let shown = try Self.hostOnly(host)
        // What's cut is the start: more before it draws the same, and another end draws differently.
        #expect(!ScriptDrawing.differ(shown, try Self.hostOnly("login." + host)), "the start is cut")
        let otherSite = try Self.hostOnly("accounts.example-bank.com.session-check.attacker.test")
        #expect(ScriptDrawing.differ(shown, otherSite), "the end shows")
    }

    /// A page's title is someone else's words, of any length.
    @Test("A page's title shows at most the lines its look allows, however long the page made it")
    func titleLineLimit() throws {
        let url = try #require(URL(string: "https://example.com"))
        let destination = try #require(LinkDestination(url: url))
        func height(words: Int) throws -> Int {
            let title = Text(verbatim: Array(repeating: "title", count: words).joined(separator: " "))
            let card = LinkCard(LinkSummary(destination: destination, title: title))
            return try ScriptDrawing.draw(card, textSize: .large, width: 220).frame.height
        }
        let long = try height(words: 60)
        #expect(try height(words: 2) < long, "a long title takes more lines than a short one")
        #expect(try height(words: 400) == long, "past the limit, a longer title takes no more")
    }

    @Test("Removing a compact card's preview runs the app's action, written at info")
    func removing() {
        let log = ComponentLog()
        var removed = 0
        LinkCardLook.remove(events: LinkCardEvents(log: log.log)) { removed += 1 }
        #expect(removed == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "removed")])
    }

    @Test(
        "It draws inside its frame in every theme and direction, full and compact",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Narrower than the frame, which leaves room around the card for its shadow where the theme raises cards.
        let full = LinkCard(try Self.link()).frame(width: 220)
        try ComponentDirection.expectDraws(full, width: 260, height: 320, family: family, direction: direction)
        let compact = LinkCard(try Self.link(), style: .compact) {}.frame(width: 220)
        try ComponentDirection.expectDraws(compact, width: 260, height: 160, family: family, direction: direction)
    }

    @Test(
        "A title in each script shows whole, wrapping at the largest sizes, inside a full card and a compact one",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let url = try #require(URL(string: "https://example.com"))
        let destination = try #require(LinkDestination(url: url))
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            LinkCard(LinkSummary(destination: destination, title: title, detail: Text(verbatim: sample.label)))
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            LinkCard(LinkSummary(destination: destination, title: title), style: .compact) {}
        }
    }

    @Test("Its padding, spacing, picture's shape and thumbnail come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = LinkCardMetrics(LinkCardTokens(), in: theme)
        #expect(standard.padding == theme.spacing.medium)
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.imageAspectRatio == 2)
        #expect(standard.thumbnailSide == theme.sizes.controlSide(.large))
        let custom = LinkCardMetrics(
            LinkCardTokens(padding: 6, spacing: 3, imageAspectRatio: 1.5, thumbnailSide: 50),
            in: theme
        )
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((3 * theme.density.scale).rounded()))
        #expect(custom.imageAspectRatio == 1.5)
        #expect(custom.thumbnailSide == TokenSafety.length((50 * theme.density.scale).rounded()))
        #expect(LinkCardMetrics(LinkCardTokens(imageAspectRatio: -1), in: theme).imageAspectRatio == 2)
    }
}
