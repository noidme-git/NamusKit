import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An order in a list of orders: where it stands and when, read first, then its first lines as a line of an order
/// reads, the rest counted in the kit's words, all one button that opens it, and the app's own actions after it as
/// buttons of their own.
@MainActor
struct OrderRowTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = OrderRowLook

    /// Records what ran: the order opening, or the app's actions by identifier.
    final class Runs {
        var ids: [String] = []
    }

    /// 4 Dec 2026, in the morning.
    static let placed = Date(timeIntervalSince1970: 1_796_371_200)

    static func line(_ id: String, _ title: String) -> CartLine {
        CartLine(id: id, title: Text(verbatim: title), price: Price(amount: 499, currencyCode: "INR"))
    }

    static let lines = [
        OrderSummary.Line(line("shirt", "Cotton shirt"), quantity: 2),
        OrderSummary.Line(line("mug", "Steel mug")),
        OrderSummary.Line(line("lamp", "Desk lamp")),
        OrderSummary.Line(line("rug", "Jute rug"))
    ]

    static func order(
        _ lines: [OrderSummary.Line] = lines,
        status: String = "Delivered",
        tone: Tone = .success
    ) -> OrderSummary {
        OrderSummary(id: "order-7", status: Text(verbatim: status), statusTone: tone, date: placed, lines: lines)
    }

    static func actions(_ runs: Runs) -> [MenuAction] {
        [
            MenuAction(id: "track", String("Track")) { runs.ids.append("track") },
            MenuAction(id: "again", String("Buy again"), systemImage: "arrow.clockwise") { runs.ids.append("again") }
        ]
    }

    static func row(
        _ order: OrderSummary = order(),
        shownLines: Int = 2,
        actions: [MenuAction] = [],
        runs: Runs = Runs()
    ) -> some View {
        OrderRow(order, shownLines: shownLines, actions: actions) {
            runs.ids.append("open")
        }
        .frame(width: 360)
    }

    // MARK: - Lines

    @Test("It shows the first lines, as many as the app says, and counts the rest")
    func firstLinesAndTheRest() {
        let split = Look.split(Self.lines, showing: 2)
        #expect(split.shown.map(\.id) == ["shirt", "mug"])
        #expect(split.hidden == 2)
        let all = Look.split(Self.lines, showing: 4)
        #expect(all.shown.count == 4 && all.hidden == 0, "nothing counted where every line shows")
        let more = Look.split(Self.lines, showing: 9)
        #expect(more.shown.count == 4 && more.hidden == 0)
        let least = Look.split(Self.lines, showing: 0)
        #expect(least.shown.map(\.id) == ["shirt"] && least.hidden == 3, "at least one line shows")
        let none = Look.split([], showing: 2)
        #expect(none.shown.isEmpty && none.hidden == 0)
    }

    @Test("Drawn, each line it shows is a line of an order, with how many where the app gives it, and no other")
    func drawnLines() {
        let values = AppliedAccessibilityReading.values(in: Self.row())
        #expect(values.count { $0 == CartRowLook.wordsAccessibility } == 2, "two lines' words, as a summary reads")
        #expect(values.contains(CartRowLook.quantityAccessibility(2)), "the shirt's two")
        let one = AppliedAccessibilityReading.values(in: Self.row(Self.order(Array(Self.lines.prefix(1)))))
        #expect(one.count { $0 == CartRowLook.wordsAccessibility } == 1)
    }

    @Test("The rest are counted in the kit's words, after the lines; nothing is counted where every line shows")
    func moreWords() throws {
        #expect(Look.moreAccessibility(2).label.words?.spokenEnglish == "2 more")
        let values = AppliedAccessibilityReading.values(in: Self.row())
        let more = try #require(values.first { $0 == Look.moreAccessibility(2) })
        #expect(more.sortPriority < CartRowLook.wordsAccessibility.sortPriority, "read after the lines")
        let all = AppliedAccessibilityReading.values(in: Self.row(shownLines: 4))
        #expect(!all.contains { $0.label.words?.spokenEnglish?.hasSuffix("more") == true })
    }

    // MARK: - What VoiceOver reads

    @Test("Where it stands and when are read first, before the lines")
    func statusFirst() throws {
        let values = AppliedAccessibilityReading.values(in: Self.row())
        let header = try #require(values.first { $0 == Look.headerAccessibility })
        #expect(header.element == .combined)
        #expect(header.sortPriority > CartRowLook.wordsAccessibility.sortPriority)
    }

    @Test("When is the order's date, read in full as a date reads")
    func dateRead() {
        let calendar = Calendar(identifier: .gregorian)
        let utc = TimeZone(identifier: "UTC") ?? .gmt
        let locale = Locale(identifier: "en_IN")
        let values = AppliedAccessibilityReading.values(
            in: Self.row()
                .environment(\.calendar, calendar)
                .environment(\.timeZone, utc)
                .environment(\.locale, locale)
        )
        let moment = TimestampMoment(
            date: Self.placed,
            now: Self.placed,
            calendar: calendar,
            timeZone: utc,
            locale: locale
        )
        #expect(values.contains(TimestampFormat.accessibility(.date, at: moment)))
    }

    @Test("Where it stands is a badge drawn in the app's tone, and in no other")
    func statusTone() throws {
        let palette = Theme.Family.solid.theme.palette(for: .light)
        let drawn = { (tone: Tone) in
            try ComponentDirection.draw(
                OrderRow(Self.order(Array(Self.lines.prefix(1)), tone: tone)) {}.frame(width: 360),
                in: .solid,
                direction: .leftToRight
            )
        }
        let cancelled = try drawn(.danger)
        let delivered = try drawn(.success)
        #expect(!cancelled.rows(showing: palette[.danger].fill).isEmpty, "the danger tone's fill")
        #expect(cancelled.rows(showing: palette[.success].fill).isEmpty, "and not the success tone's")
        #expect(!delivered.rows(showing: palette[.success].fill).isEmpty, "the success tone's fill")
        #expect(delivered.rows(showing: palette[.danger].fill).isEmpty, "and not the danger tone's")
    }

    @Test("It's a group: the button that opens the order, then each of the app's actions, a button of its own")
    func container() {
        let actions = Self.actions(Runs())
        let values = AppliedAccessibilityReading.values(in: Self.row(actions: actions))
        #expect(values.contains(Look.accessibility))
        #expect(Look.accessibility.element == .container)
        #expect(values.contains(Look.openAccessibility))
        for item in actions {
            #expect(values.contains(MenuActionButtons.accessibility(item)), "\(item.id)")
        }
        #expect(MenuActionButtons.accessibility(actions[1]).label.words?.spokenEnglish == "Buy again")
        let plain = AppliedAccessibilityReading.values(in: Self.row())
        #expect(
            !plain.contains { $0 == MenuActionButtons.accessibility(actions[0]) },
            "no buttons where the app gives none"
        )
    }

    // MARK: - What a person does

    @Test("Activating the order opens it and writes it, its identifier redacted")
    func opens() throws {
        let runs = Runs()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.row(runs: runs).log(log.log))
        try drawn.activate { $0 == Look.openAccessibility }
        #expect(runs.ids == ["open"])
        let opened = log.sink.entries.filter { $0.message.hasPrefix("opened") }
        #expect(opened.count == 1)
        #expect(opened.first?.level == .info)
        #expect(opened.first?.message.contains("order-7") == false, "the identifier is redacted")
    }

    @Test("Each of the app's actions runs its own and writes its place, never its words or the order's identifier")
    func actionsRun() throws {
        let runs = Runs()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.row(actions: Self.actions(runs), runs: runs).log(log.log))
        try drawn.activate(named: "Buy again")
        #expect(runs.ids == ["again"])
        let tapped = log.sink.entries.filter { $0.message.hasPrefix("actionTapped") }
        #expect(tapped.count == 1)
        #expect(tapped.first?.level == .info)
        #expect(tapped.first?.message.hasPrefix("actionTapped index=1 ") == true)
        #expect(tapped.first?.message.contains("order-7") == false)
        #expect(tapped.first?.message.contains("Buy again") == false)
    }

    @Test("An action the row no longer holds runs nothing and writes nothing")
    func staleAction() {
        let runs = Runs()
        let log = ComponentLog()
        Look.run("gone", in: Self.actions(runs), orderID: "order-7", events: OrderRowEvents(log: log.log))
        #expect(runs.ids.isEmpty)
        #expect(log.sink.entries.isEmpty)
    }

    // MARK: - Drawn

    @Test(
        "It draws whole in every theme, from the leading edge in either direction, with and without actions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let rows = VStack(spacing: 8) {
            Self.row(actions: Self.actions(Runs()))
            Self.row(Self.order(Array(Self.lines.prefix(1)), status: "Cancelled"))
        }
        .padding(20)
        try ComponentDirection.expectDraws(rows, width: 400, height: 640, family: family, direction: direction)
    }

    @Test(
        "Its status starts at the leading edge, in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func statusLeading(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: OrderRow(
                OrderSummary(
                    id: "o",
                    status: ComponentDirection.probe(ComponentDirection.red),
                    date: Self.placed,
                    lines: [OrderSummary.Line(Self.line("a", "A"))]
                )
            ) {}
            .frame(width: 360),
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow phone", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            OrderRow(Self.order(), actions: Self.actions(Runs())) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "Its status and lines in each script show inside a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let lines = [
            OrderSummary.Line(Self.line("s", sample.title), quantity: 3),
            OrderSummary.Line(Self.line("t", "T"))
        ]
        try withKnownIssue("""
            CartRow's quantity line, in a line of an order, draws outside a narrow phone in Hindi at the largest text \
            size: a CartRow alone does, with an English title and no price, so it's the kit's Quantity and its number
            """) {
            try ComponentScripts.expectInside(
                OrderRow(
                    OrderSummary(id: "o", status: Text(verbatim: sample.label), date: Self.placed, lines: lines),
                    shownLines: 1
                ) {},
                textSize: textSize,
                locale: sample.nativeDigits,
                width: ComponentScripts.narrowWidth
            )
        } when: {
            sample.language == "hi" && textSize == .accessibility5
        }
    }

    @Test(
        "Its status, count and lines without a quantity, in each script, show inside a narrow phone at every size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scriptsWithoutQuantity(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let lines = [OrderSummary.Line(Self.line("s", sample.title)), OrderSummary.Line(Self.line("t", "T"))]
        try ComponentScripts.expectInside(
            OrderRow(
                OrderSummary(id: "o", status: Text(verbatim: sample.label), date: Self.placed, lines: lines),
                shownLines: 1
            ) {},
            textSize: textSize,
            locale: sample.nativeDigits,
            width: ComponentScripts.narrowWidth
        )
    }
}
