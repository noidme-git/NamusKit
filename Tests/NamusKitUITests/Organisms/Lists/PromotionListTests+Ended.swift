import SwiftUI
import Testing
@testable import NamusKitUI

/// Groups under their titles, the last day an offer can be used, and offers that ended: used or expired, dimmed but
/// for their badge, last, in a closed section under the app's title where it gives one.
extension PromotionListTests {
    /// 31 December 2026 at 20:00 UTC: still the 31st in UTC, already 1 January in India.
    static let lastDay = Date(timeIntervalSince1970: 1_798_747_200)

    /// A coupon used already, in the coupons' group, and a sale's offer whose last day passed.
    static let ended = [
        Promotion(
            id: "welcome",
            title: Text(verbatim: "₹50 off your next order"),
            code: "WELCOME50",
            terms: Text(verbatim: "Once for each account."),
            group: Text(verbatim: "Coupons"),
            status: .used
        ),
        Promotion(id: "festive", title: Text(verbatim: "15% off festive picks"), validUntil: lastDay, status: .expired)
    ]

    /// Offers in two groups and in none, between the ones that ended, in the app's order.
    static let grouped = [
        Promotion(id: "card", title: Text(verbatim: "10% off with credit cards"), group: Text(verbatim: "Bank offers")),
        Promotion(
            id: "first",
            title: Text(verbatim: "₹100 off your first order"),
            code: "FIRST100",
            validUntil: lastDay,
            group: Text(verbatim: "Coupons")
        ),
        ended[0],
        Promotion(id: "cashback", title: Text(verbatim: "5% cashback on this order")),
        Promotion(id: "upi", title: Text(verbatim: "₹25 off paying by UPI"), group: Text(verbatim: "Bank offers")),
        ended[1]
    ]

    /// Solid red squares, where the list shows the app's words.
    static var red: Text {
        ComponentDirection.probe(ComponentDirection.red)
    }

    /// Solid blue squares, one more than the red ones.
    static var blue: Text {
        ComponentDirection.probe(ComponentDirection.blue, squares: 4)
    }

    /// Whether `view`, drawn in the solid theme left to right, draws anything in red at full strength.
    static func drawsRed(_ view: some View) throws -> Bool {
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        return !pixels.rows(showing: ComponentDirection.red).isEmpty
    }

    /// The day an offer is valid till, in British English and the Gregorian calendar, in `timeZone`.
    static func validity(in timeZone: TimeZone) -> Date.FormatStyle {
        PromotionListLook.validityStyle(
            locale: Locale(identifier: "en_GB"),
            calendar: Calendar(identifier: .gregorian),
            timeZone: timeZone
        )
    }

    // MARK: - Groups, last days and offers that ended (X74)

    @Test("Offers that can be used come first, those in no group, then each group where its first comes; ended, last")
    func arranged() {
        let arrangement = PromotionListLook.arranged(Self.grouped)
        #expect(arrangement.live.map(\.id) == ["cashback", "card", "upi", "first"])
        #expect(arrangement.ended.map(\.id) == ["welcome", "festive"], "in the app's order, out of their groups")
        let groups = PromotionListLook.groups(of: arrangement.live)
        #expect(groups.map { $0.promotions.map(\.id) } == [["cashback"], ["card", "upi"], ["first"]])
        #expect(groups.map(\.title) == [nil, Text(verbatim: "Bank offers"), Text(verbatim: "Coupons")])
        #expect(groups.map(\.id) == ["cashback", "card", "first"], "each run by the offer that starts it")
        #expect(PromotionListLook.groups(of: Self.offers).count == 1, "no group: one run under the list's title")
    }

    /// A run known by its place took another run's views when an offer before it ended, and lost what they held.
    @Test("A run of offers keeps its identity when an offer before it ends, as the offer leading it stays the same")
    func groupIdentity() {
        let live = PromotionListLook.groups(of: PromotionListLook.arranged(Self.grouped).live)
        var ended = Self.grouped
        ended[3].status = .expired
        let after = PromotionListLook.groups(of: PromotionListLook.arranged(ended).live)
        #expect(live.map(\.id) == ["cashback", "card", "first"])
        #expect(after.map(\.id) == ["card", "first"], "the bank offers' run is the same run, now first")
    }

    /// The rule `Promotion.group` gives the app: the kit compares titles, never their words, which change with the
    /// language, so a group's title is made one way for each of its offers.
    @Test("Offers share a heading where their group titles are equal, made alike; one made another way heads its own")
    func groupsByEqualTitles() {
        let offers = [
            Promotion(id: "card", title: Text(verbatim: "10% off with credit cards"), group: Text("Bank offers")),
            Promotion(id: "wallet", title: Text(verbatim: "₹50 off by wallet"), group: Text(verbatim: "Bank offers")),
            Promotion(id: "upi", title: Text(verbatim: "₹25 off paying by UPI"), group: Text("Bank offers"))
        ]
        let groups = PromotionListLook.groups(of: PromotionListLook.arranged(offers).live)
        #expect(groups.map { $0.promotions.map(\.id) } == [["card", "upi"], ["wallet"]])
        #expect(groups.map(\.title) == [Text("Bank offers"), Text(verbatim: "Bank offers")])
    }

    @Test("Show all counts the offers that ended last where they show open, and not where a closed section holds them")
    func endedCollapse() {
        let arrangement = PromotionListLook.arranged(Self.grouped)
        let open = arrangement.ordered(endedInSection: false)
        #expect(open.map(\.id) == ["cashback", "card", "upi", "first", "welcome", "festive"])
        #expect(arrangement.ordered(endedInSection: true).map(\.id) == ["cashback", "card", "upi", "first"])
        #expect(PromotionListLook.hiddenCount(open, collapsedCount: 2, isShowingAll: false) == 4)
        let revealed = PromotionListLook.firstRevealed(open, collapsedCount: 4)
        #expect(revealed == "welcome", "VoiceOver moves there as Show all goes")
    }

    @Test("An offer used or expired ended, and says so in a badge; one that can still be used never has")
    func endedStatus() {
        #expect(PromotionListLook.status(of: .used) == .used)
        #expect(PromotionListLook.status(of: .expired) == .expired)
        #expect(PromotionListLook.isEnded(.used) && PromotionListLook.isEnded(.expired))
        let live: [Promotion.Status] = [.applicable, .applied, .ineligible(reason: Text(verbatim: "Add more"))]
        #expect(!live.contains { PromotionListLook.isEnded($0) })
    }

    @Test("Its words: Used and Expired, keyed as an offer's, and Valid till with the day")
    func endedWords() {
        #expect(String(localized: PromotionListLook.usedWords) == "Used")
        #expect(String(localized: PromotionListLook.expiredWords) == "Expired")
        #expect(PromotionListLook.usedWords.key == "promotion-list.used")
        #expect(PromotionListLook.expiredWords.key == "promotion-list.expired")
        var words = PromotionListLook.validTillWords(Self.lastDay, style: Self.validity(in: .gmt))
        words.locale = Locale(identifier: "en_GB")
        #expect(String(localized: words) == "Valid till 31 Dec", "the day as the person's language writes it")
    }

    @Test("The last day shows where the person is: the app's moment in their time zone")
    func validityZone() throws {
        let india = try #require(TimeZone(identifier: "Asia/Kolkata"))
        #expect(Self.lastDay.formatted(Self.validity(in: .gmt)) == "31 Dec")
        #expect(Self.lastDay.formatted(Self.validity(in: india)) == "1 Jan", "already the next day there")
        var words = PromotionListLook.validTillWords(Self.lastDay, style: Self.validity(in: india))
        words.locale = Locale(identifier: "en_GB")
        #expect(String(localized: words) == "Valid till 1 Jan", "the words keep the day where the person is")
    }

    @Test("With the app's title, the offers that ended wait closed at the end; without one, they show, last")
    func endedSection() {
        let closed = AppliedAccessibilityReading.values(
            in: PromotionList(
                String("Offers"),
                promotions: Self.grouped,
                collapsedCount: nil,
                endedTitle: Text(verbatim: "Used and expired")
            )
            .frame(width: 360)
        )
        #expect(closed.filter { $0 == PromotionListLook.offerAccessibility }.count == 4, "the four that can be used")
        #expect(closed.contains(DisclosureRowLook.accessibility(isExpanded: false)), "a closed section")
        let open = AppliedAccessibilityReading.values(
            in: PromotionList(String("Offers"), promotions: Self.grouped, collapsedCount: nil).frame(width: 360)
        )
        #expect(open.filter { $0 == PromotionListLook.offerAccessibility }.count == 6)
        #expect(!open.contains(DisclosureRowLook.accessibility(isExpanded: false)))
    }

    @Test("Each group's title is a heading, under the offers in no group")
    func groupHeadings() throws {
        let values = AppliedAccessibilityReading.values(
            in: PromotionList(String("Offers"), promotions: Self.grouped, collapsedCount: nil).frame(width: 360)
        )
        let headings = values.filter { $0 == SectionHeaderLook.titleAccessibility }
        #expect(headings.count == 3, "the list's title, then each group's")
        let offers = [
            Promotion(id: "grouped", title: Text(verbatim: "₹25 off"), group: Self.red),
            Promotion(id: "alone", title: Self.blue)
        ]
        let pixels = try ComponentDirection.draw(
            PromotionList(String("Offers"), promotions: offers).frame(width: 360),
            in: .solid,
            direction: .leftToRight
        )
        let heading = pixels.rows(showing: ComponentDirection.red)
        let alone = pixels.rows(showing: ComponentDirection.blue)
        #expect(!heading.isEmpty && !alone.isEmpty)
        #expect((heading.min() ?? 0) > (alone.max() ?? .max), "the offer in no group first, then the group's title")
    }

    /// `promotion` alone in a list, drawn in the solid theme, light, left to right.
    static func drawn(_ promotion: Promotion) throws -> Pixels {
        try ComponentDirection.draw(
            PromotionList(String("Offers"), promotions: [promotion]).frame(width: 360),
            in: .solid,
            direction: .leftToRight
        )
    }

    /// Faded to half, an ended offer's detail and day fell to about 2:1 on a light card: the quieter text colour keeps
    /// every word at the contrast it holds, and the badge says the offer ended.
    @Test("An offer that ended draws its title in the quieter text colour, nothing faded, its badge at full strength")
    func endedQuieter() throws {
        let palette = Theme.Family.solid.theme.palette(for: .light)
        let live = Promotion(id: "live", title: Text(verbatim: "■■■■■■■■"))
        var used = live
        used.status = .used
        let shown = try Self.drawn(live)
        let ended = try Self.drawn(used)
        let mainRows = Set(shown.rows(showing: palette.primaryText))
        let titleRows = mainRows.subtracting(ended.rows(showing: palette.primaryText))
        #expect(!titleRows.isEmpty, "the title leaves the main text colour")
        #expect(
            titleRows.contains { !ended.columns(in: $0, drawnIn: palette.secondaryText).isEmpty },
            "for the quieter one, at full strength"
        )
        #expect(!ended.rows(showing: palette.fill).isEmpty, "the badge's fill, at full strength")
        #expect(shown.rows(showing: palette.fill).isEmpty, "no badge on an offer that can be used")
        var probed = Promotion(id: "probed", title: Self.red, detail: Self.blue)
        probed.status = .expired
        let words = try Self.drawn(probed)
        #expect(!words.rows(showing: ComponentDirection.red).isEmpty, "the app's own title colour, not faded")
        #expect(!words.rows(showing: ComponentDirection.blue).isEmpty, "the app's detail, not faded")
    }

    @Test("An offer that ended has no code, terms or action, and still reads")
    func endedHasNoAction() {
        var used = Promotion(id: "live", title: Self.red, code: "SAVE50", terms: Text(verbatim: "Once."))
        used.status = .used
        let values = AppliedAccessibilityReading.values(
            in: PromotionList(String("Offers"), promotions: [used], onApply: { _ in }, onRemove: { _ in })
                .frame(width: 360)
        )
        #expect(values.contains(PromotionListLook.offerAccessibility), "it still reads")
        #expect(!values.contains { $0.isControl } && !values.contains { $0.activation != nil }, "nothing to do")
    }

    @Test("An offer with a last day shows it on a line of its own, in the quieter text colour; one without doesn't")
    func validTillShown() throws {
        let palette = Theme.Family.solid.theme.palette(for: .light)
        let plain = Promotion(id: "first", title: Text(verbatim: "₹100 off your first order"))
        var dated = plain
        dated.validUntil = Self.lastDay
        let without = try Self.drawn(plain)
        let with = try Self.drawn(dated)
        #expect(
            with.rows(showing: palette.secondaryText).count > without.rows(showing: palette.secondaryText).count,
            "the day, in the quieter colour"
        )
        #expect(with.height > without.height, "on a line of its own")
    }

    @Test(
        "A group's title and an offer's last day, in Hindi, Tamil and Telugu, show whole at every text size",
        arguments: ScriptSample.all
    )
    func groupScripts(sample: ScriptSample) throws {
        for textSize in ScriptRenderingTests.textSizes {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
                PromotionList(
                    String("Offers"),
                    promotions: [Promotion(id: "first", title: title, validUntil: Self.lastDay, group: title)]
                )
            }
        }
    }

    @Test(
        "With groups, last days, actions and offers that ended, it draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func everythingDraws(family: Theme.Family, direction: LayoutDirection) throws {
        let lists = VStack(spacing: 8) {
            PromotionList(String("Offers"), promotions: Self.grouped, collapsedCount: nil, onApply: { _ in })
            PromotionList(
                String("Offers"),
                promotions: Self.offers + Self.ended,
                endedTitle: Text(verbatim: "Used and expired"),
                onRemove: { _ in }
            )
        }
        .frame(width: 360)
        .padding(20)
        try ComponentDirection.expectDraws(lists, width: 400, height: 1_100, family: family, direction: direction)
    }

    @Test(
        "With groups, last days, actions and ended offers, at the largest text size it stays inside a narrow phone",
        arguments: ScriptRenderingTests.textSizes
    )
    func everythingLargest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            PromotionList(
                String("Offers"),
                promotions: Self.grouped + Self.offers,
                collapsedCount: nil,
                onApply: { _ in },
                onRemove: { _ in }
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
