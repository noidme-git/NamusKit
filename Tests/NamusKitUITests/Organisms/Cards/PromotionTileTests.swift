import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A tile for one group of offers in a sideways row, which opens the app's list of them: what a tap writes, its
/// states drawn, its order either way round, and its words at large sizes and in other scripts.
@MainActor
struct PromotionTileTests {
    static let headline = Text(verbatim: "Up to ₹750 off with select debit cards")

    /// A tile with the app's words, at `index`, doing nothing when tapped.
    static func tile(
        _ title: Text = Text(verbatim: "Card offers"),
        headline: Text = Self.headline,
        isApplied: Bool = false,
        unavailableReason: Text? = nil
    ) -> PromotionTile {
        PromotionTile(
            title,
            headline: headline,
            detail: Text(verbatim: "4 offers"),
            systemImage: "creditcard",
            isApplied: isApplied,
            unavailableReason: unavailableReason,
            index: 2
        ) {}
    }

    /// `view` drawn in the solid theme, light, left to right, a tile's width.
    static func drawn(_ view: some View, family: Theme.Family = .solid) throws -> Pixels {
        try ComponentDirection.draw(view.frame(width: 180), in: family, direction: .leftToRight)
    }

    /// Whether two drawings are the same, pixel for pixel.
    static func same(_ one: Pixels, _ other: Pixels) -> Bool {
        guard one.width == other.width, one.height == other.height else { return false }
        for row in 0..<one.height {
            for column in 0..<one.width {
                let mine = one.colour(column: column, row: row)
                let theirs = other.colour(column: column, row: row)
                if mine.colour != theirs.colour || mine.alpha != theirs.alpha {
                    return false
                }
            }
        }
        return true
    }

    @Test("A tap writes the tile's place at info, then opens the app's list; never its words")
    func opens() {
        let log = ComponentLog()
        let opened = HeldValue(0)
        let entriesBefore = HeldValue(-1)
        PromotionTileLook.open(index: 2, events: PromotionTileEvents(log: log.log)) {
            opened.value += 1
            entriesBefore.value = log.sink.entries.count
        }
        #expect(opened.value == 1)
        #expect(entriesBefore.value == 1, "written before the app's list opens")
        #expect(log.written == [LogCoverageTests.Written(.info, "opened index=2")])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.promotion-tile" })
    }

    @Test("Drawing it writes nothing, and nothing it writes holds the app's words")
    func neverTheWords() {
        let log = ComponentLog()
        let appText = Text(verbatim: LogCoverageTests.appText)
        _ = Stage(Self.tile(appText, headline: appText, isApplied: true, unavailableReason: appText).log(log.log))
        #expect(log.sink.entries.isEmpty)
    }

    /// VoiceOver reads a card button as the system reads a button, by its content: the title, the headline, the
    /// detail, "Applied" or the reason, in the order drawn. The symbol says nothing the title doesn't.
    @Test("It's one button, read by its content, with nothing of its own for VoiceOver but the button's chrome")
    func oneButton() {
        let chrome = ButtonChromeLook.labelAccessibility
        for tile in [Self.tile(), Self.tile(unavailableReason: Text(verbatim: "Not here"))] {
            let applied = AppliedAccessibilityReading.values(in: tile)
            #expect(applied.contains(chrome))
            #expect(applied.filter { !$0.isHidden }.allSatisfy { $0 == chrome })
        }
        // Applied, its check and its word are one caption label inside the button, read as the word.
        let applied = AppliedAccessibilityReading.values(in: Self.tile(isApplied: true)).filter { !$0.isHidden }
        #expect(applied.contains(CaptionLabelStyle.accessibility))
        #expect(applied.allSatisfy { $0 == chrome || $0 == CaptionLabelStyle.accessibility })
    }

    @Test("Applied adds the coupon field's check and \"Applied\", in success's tone, under the tile's words")
    func applied() throws {
        let highlight = PromotionTileLook.appliedHighlight
        #expect(highlight.systemImage == CouponFieldLook.appliedSymbol)
        #expect(highlight.tone == .success)
        #expect(highlight.title == Text(CouponFieldLook.appliedWords))
        #expect(try Self.drawn(Self.tile(isApplied: true)).height > Self.drawn(Self.tile()).height)
    }

    /// A tile whose offer can't be used on this order is dimmed as every disabled card button is, and says why.
    @Test("Given a reason, the tile is a disabled card that shows the reason", arguments: Theme.Family.allCases)
    func unavailable(family: Theme.Family) throws {
        let reason = Text(verbatim: "Not on this order")
        let unavailable = try Self.drawn(Self.tile(unavailableReason: reason), family: family)
        let disabledAgain = try Self.drawn(Self.tile(unavailableReason: reason).disabled(true), family: family)
        let available = try Self.drawn(Self.tile(), family: family)
        let disabled = try Self.drawn(Self.tile().disabled(true), family: family)
        // Disabling it again changes nothing, as it's disabled already; an available tile it changes.
        #expect(Self.same(unavailable, disabledAgain), "\(family)")
        #expect(!Self.same(available, disabled), "\(family)")
        #expect(unavailable.height > available.height, "\(family): the reason is drawn")
    }

    @Test(
        "The symbol leads the title, and the words start at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func order(family: Theme.Family, direction: LayoutDirection) throws {
        let tile = Self.tile(ComponentDirection.probe(ComponentDirection.red)).frame(width: 220)
        let symbol = family.theme.palette(for: .light).accent.fill
        try ComponentDirection.expect(symbol, before: ComponentDirection.red, in: tile, family: family,
                                      direction: direction)
        try ComponentDirection.expect(ComponentDirection.red, isLeading: true, in: tile, family: family,
                                      direction: direction)
    }

    @Test("The headline takes two lines, and as many as it needs at accessibility text sizes")
    func headlineLines() throws {
        let long = Text(verbatim: String(repeating: "Up to ₹750 off with select debit cards. ", count: 6))
        func height(at textSize: DynamicTypeSize) throws -> Int {
            try Self.drawn(Self.tile(headline: long).environment(\.dynamicTypeSize, textSize)).height
        }
        let short = try Self.drawn(Self.tile()).height
        #expect(try height(at: .large) < short * 2)
        #expect(try height(at: .accessibility1) > height(at: .large))
    }

    @Test(
        "Its title in Hindi, Tamil and Telugu shows whole, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            Self.tile(title)
        }
    }
}
