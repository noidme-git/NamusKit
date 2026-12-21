import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A row that opens to show its content: what a tap does and writes, what VoiceOver reads open and closed, where its
/// parts fall either way round, that its content shows only while it's open, that the system's disclosure group drawn
/// in its style reads alike, and that it dims while disabled.
@MainActor
struct DisclosureRowTests {
    static let question = "Can I cancel after paying?"
    static let answer = "Yes, until it ships."

    /// A row titled `title` over an answer, open where `isExpanded`.
    static func row(_ title: Text = Text(verbatim: question), isExpanded: Bool = false) -> some View {
        row(title, isExpanded: isExpanded) { Text(verbatim: answer) }
    }

    /// A row titled `title` over `content`, open where `isExpanded`.
    static func row(
        _ title: Text = Text(verbatim: question),
        isExpanded: Bool = false,
        @ViewBuilder content: () -> some View
    ) -> some View {
        DisclosureRow(title, isExpanded: .constant(isExpanded), content: content)
    }

    @Test("A tap opens a closed row and closes an open one, writing which at info first")
    func toggle() {
        let log = ComponentLog()
        let isExpanded = HeldValue(false)
        let events = DisclosureRowEvents(log: log.log)
        #expect(DisclosureRowLook.toggle(isExpanded.binding, motion: .standard, events: events), "it opened")
        #expect(isExpanded.value)
        #expect(!DisclosureRowLook.toggle(isExpanded.binding, motion: .standard, events: events), "it closed")
        #expect(!isExpanded.value)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "expanded"),
            LogCoverageTests.Written(.info, "collapsed")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.disclosure-row" })
    }

    /// A tap was proven only through the look's seam, so VoiceOver's activation could have skipped the log or the
    /// app's binding with every test green.
    @Test("Activating the drawn row, as VoiceOver does, opens it through the app's binding and writes it")
    func drawnActivation() throws {
        let log = ComponentLog()
        let isExpanded = HeldValue(false)
        let drawn = DrawnAccessibility(
            DisclosureRow(Text(verbatim: Self.question), isExpanded: isExpanded.binding) {
                Text(verbatim: Self.answer)
            }
            .log(log.log)
        )
        try drawn.activate { $0 == DisclosureRowLook.accessibility(isExpanded: false) }
        #expect(isExpanded.value)
        #expect(log.written == [LogCoverageTests.Written(.info, "expanded")])
    }

    @Test("Drawing it writes nothing, and nothing it writes holds its title or content")
    func neverTheWords() {
        let log = ComponentLog()
        let appText = LogCoverageTests.appText
        _ = Stage(Self.row(Text(verbatim: appText), isExpanded: true) { Text(verbatim: appText) }.log(log.log))
        #expect(log.sink.entries.isEmpty)
        _ = DisclosureRowLook.toggle(.constant(false), motion: .standard, events: DisclosureRowEvents(log: log.log))
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(appText) })
    }

    @Test("VoiceOver reads one button by its title, then \"Expanded\" or \"Collapsed\"", arguments: [
        (true, "Expanded"),
        (false, "Collapsed")
    ])
    func reading(isExpanded: Bool, value: String) {
        let button = DisclosureRowLook.accessibility(isExpanded: isExpanded)
        #expect(button.label == .own, "the title names it, so Voice Control answers to it")
        #expect(!button.isHidden)
        #expect(button.englishValue == value)
        #expect((button.minimumHitSide ?? 0) >= HitArea.minimumSize)
        let applied = AppliedAccessibilityReading.values(in: Self.row(isExpanded: isExpanded))
        #expect(applied.contains(button))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        // The chevron says nothing the value doesn't.
        let hidesChevron = applied.contains { $0.isHidden }
        #expect(hidesChevron)
        // Open, the content is a group VoiceOver moves into.
        #expect(applied.contains(DisclosureRowLook.contentAccessibility) == isExpanded)
        #expect(DisclosureRowLook.contentAccessibility.element == .container)
    }

    /// Before, each view in the content took the row's space under it and its own group, so two views made two groups
    /// and a gap after each.
    @Test("Several views in the content are one group, stacked with nothing between them and the row's space once")
    func severalViews() throws {
        func height(views: Int) throws -> Int {
            let row = Self.row(isExpanded: true) {
                ForEach(0..<views, id: \.self) { _ in
                    Color.clear.frame(height: 20)
                }
            }
            return try ComponentDirection.draw(row.frame(width: 300), in: .solid, direction: .leftToRight).height
        }
        // 20 points a view, at two pixels a point.
        #expect(try height(views: 2) - height(views: 1) == 40)
        #expect(try height(views: 3) - height(views: 2) == 40)
        let applied = AppliedAccessibilityReading.values(in: Self.row(isExpanded: true) {
            Text(verbatim: Self.answer)
            Text(verbatim: Self.question)
        })
        #expect(applied.filter { $0 == DisclosureRowLook.contentAccessibility }.count == 1)
    }

    @Test("Its value words are the kit's, keyed by their use")
    func words() {
        #expect(DisclosureRowLook.expandedWords.key == "disclosure-row.expanded")
        #expect(DisclosureRowLook.collapsedWords.key == "disclosure-row.collapsed")
    }

    @Test("The chevron points along the line while it's closed and down while it's open")
    func chevrons() {
        #expect(DisclosureRowLook.chevron(isExpanded: false) == "chevron.forward")
        #expect(DisclosureRowLook.chevron(isExpanded: true) == "chevron.down")
    }

    @Test("Its content shows only while it's open", arguments: Theme.Family.allCases)
    func content(family: Theme.Family) throws {
        func drawn(isExpanded: Bool) throws -> Pixels {
            let row = Self.row(isExpanded: isExpanded) { ComponentDirection.probe(ComponentDirection.red) }
            return try ComponentDirection.draw(row.frame(width: 300), in: family, direction: .leftToRight)
        }
        let closed = try drawn(isExpanded: false)
        let open = try drawn(isExpanded: true)
        #expect(closed.count(of: ComponentDirection.red, inColumns: 0..<closed.width) == 0, "\(family)")
        #expect(open.count(of: ComponentDirection.red, inColumns: 0..<open.width) > 0, "\(family)")
        #expect(open.height > closed.height, "\(family)")
    }

    @Test(
        "The title leads and the chevron trails, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func order(family: Theme.Family, direction: LayoutDirection) throws {
        let palette = family.theme.palette(for: .light)
        let row = Self.row(ComponentDirection.probe(ComponentDirection.red)).frame(width: 300)
        try ComponentDirection.expect(ComponentDirection.red, before: palette.icon, in: row, family: family,
                                      direction: direction)
    }

    @Test("The system's disclosure group, in its style, reads and draws as the row does", arguments: [false, true])
    func style(isExpanded: Bool) throws {
        let group = DisclosureGroup(isExpanded: .constant(isExpanded)) {
            Text(verbatim: Self.answer)
        } label: {
            Text(verbatim: Self.question)
        }
        .disclosureGroupStyle(DisclosureRowStyle())
        let applied = AppliedAccessibilityReading.values(in: group)
        #expect(applied.contains(DisclosureRowLook.accessibility(isExpanded: isExpanded)))
        let styled = try ComponentDirection.draw(group.frame(width: 300), in: .solid, direction: .leftToRight)
        let row = try ComponentDirection.draw(
            Self.row(isExpanded: isExpanded).frame(width: 300),
            in: .solid,
            direction: .leftToRight
        )
        #expect(styled.height == row.height)
    }

    /// The drawing has no background, so the dimmed title keeps its colour and loses opacity: no pixel of it is
    /// wholly opaque.
    @Test("Disabled, it dims to the theme's disabled opacity", arguments: Theme.Family.allCases)
    func disabled(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        func opaqueTitle(_ pixels: Pixels) -> Int {
            (0..<pixels.height).reduce(0) { $0 + pixels.columns(in: $1, drawnIn: palette.primaryText).count }
        }
        let title = Text(verbatim: "Kq3 Returns")
        let enabled = try ComponentDirection.draw(Self.row(title), in: family, direction: .leftToRight)
        let dimmed = try ComponentDirection.draw(Self.row(title).disabled(true), in: family, direction: .leftToRight)
        #expect(opaqueTitle(enabled) > 0, "\(family)")
        #expect(opaqueTitle(dimmed) == 0, "\(family)")
    }

    @Test("The title wraps to as many lines as it needs, never cut")
    func wraps() throws {
        func height(repeating count: Int) throws -> Int {
            let title = Text(verbatim: String(repeating: "Can I cancel an order after paying for it? ", count: count))
            let row = Self.row(title).frame(width: 240)
            return try ComponentDirection.draw(row, in: .glass, direction: .leftToRight).height
        }
        #expect(try height(repeating: 4) > height(repeating: 1))
        #expect(try height(repeating: 8) > height(repeating: 4))
    }

    @Test(
        "Its title in Hindi, Tamil and Telugu shows whole, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            DisclosureRow(title) { EmptyView() }
        }
    }
}
