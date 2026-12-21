import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CompletionListTests {
    typealias Written = LogCoverageTests.Written
    typealias Look = CompletionListLook

    struct Person: Identifiable, Hashable {
        let id: String
        let name: String
    }

    static let people = [
        Person(id: "asha", name: "Asha Rao"),
        Person(id: "ravi", name: "Ravi Kumar"),
        Person(id: "meera", name: "Meera Iyer")
    ]
    static let english = Locale(identifier: "en")

    /// A field with the list under it, and room below it for the list.
    static func field(
        isPresented: Binding<Bool> = .constant(true),
        items: [Person] = people,
        onChoose: @escaping (Person) -> Void = { _ in }
    ) -> some View {
        VStack(spacing: 0) {
            Text(verbatim: "@a")
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .surface(.field)
                .completionList(isPresented: isPresented, items: items, onChoose: onChoose) { person in
                    Text(verbatim: person.name)
                }
            Spacer(minLength: 0)
        }
        .frame(width: 320, height: 360)
    }

    /// A field all in the first probe colour, 44 points tall, with the list past its `edge` in rows of the second: at
    /// the top of a space with room under it, or at the foot of one with room over it.
    static func probedField(edge: VerticalEdge, isPresented: Bool = true) -> some View {
        Color(ComponentDirection.red)
            .frame(height: 44)
            .completionList(isPresented: .constant(isPresented), items: people, edge: edge) { _ in } row: { _ in
                ComponentDirection.probe(ComponentDirection.blue)
            }
            .frame(width: 320, height: 360, alignment: edge == .top ? .bottom : .top)
    }

    /// Eight people: more rows than 120 points of room take.
    static let many = (0..<8).map { Person(id: "\($0)", name: "Person \($0)") }

    /// A row of `many`: the first in the first probe colour, the last in the second, the others by name.
    static func probedRow(_ person: Person) -> Text {
        if person.id == many.first?.id {
            ComponentDirection.probe(ComponentDirection.red)
        } else if person.id == many.last?.id {
            ComponentDirection.probe(ComponentDirection.blue)
        } else {
            Text(verbatim: person.name)
        }
    }

    /// The rows of `many` in 120 points of room, `highlighted` as the keyboard left them.
    static func shortPanel(highlighted: Int?) -> some View {
        CompletionListPanel(items: many, highlighted: highlighted) { _, _ in } row: { probedRow($0) }
            .frame(width: 320, height: 120)
    }

    /// The rows of pixels ``shortPanel(highlighted:)``'s room takes: 120 points at 2 pixels a point, inside the
    /// drawing's 8 points of padding.
    static let shortRoom = 16..<(16 + 240)

    /// The rows of pixels, top first, that show each probe colour, `view` drawn in the solid theme.
    static func probeRows(_ view: some View) throws -> (red: [Int], blue: [Int]) {
        let pixels = try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
        return (pixels.rows(showing: ComponentDirection.red), pixels.rows(showing: ComponentDirection.blue))
    }

    /// A field at the top of a tall space, with twelve rows under it, far more than 240 points take.
    static func fieldWithManyRows() -> some View {
        Color(ComponentDirection.red)
            .frame(height: 44)
            .completionList(isPresented: .constant(true), items: (0..<12).map { Person(id: "\($0)", name: "") }) { _ in
            } row: { _ in
                ComponentDirection.probe(ComponentDirection.blue)
            }
            .frame(width: 320, height: 640, alignment: .top)
    }

    @Test("Arrow keys move the highlight a row at a time, from the first going down or the last going up")
    func arrows() {
        #expect(Look.highlight(after: nil, moving: .down, count: 3) == 0)
        #expect(Look.highlight(after: nil, moving: .up, count: 3) == 2)
        #expect(Look.highlight(after: 0, moving: .down, count: 3) == 1)
        #expect(Look.highlight(after: 2, moving: .down, count: 3) == 2, "it stops at the last")
        #expect(Look.highlight(after: 0, moving: .up, count: 3) == 0, "it stops at the first")
        #expect(Look.highlight(after: 5, moving: .up, count: 3) == 2, "past fewer rows, it comes back to the last")
        #expect(Look.highlight(after: nil, moving: .down, count: 0) == nil)
    }

    @Test("A tap chooses its row: the app gets the item, the list closes, and the log has its place and the tap")
    func tap() {
        let log = ComponentLog()
        let isPresented = HeldValue(true)
        var chosen: [String] = []
        Look.choose(
            Self.people[1],
            at: 1,
            source: .tap,
            isPresented: isPresented.binding,
            events: CompletionListEvents(log: log.log)
        ) { chosen.append($0.id) }
        #expect(chosen == ["ravi"])
        #expect(isPresented.value == false)
        #expect(log.written == [Written(.info, "chosen index=1 source=tap")])
    }

    @Test("Return chooses the highlighted row, and with none highlighted goes on to the field")
    func returnKey() {
        let log = ComponentLog()
        let events = CompletionListEvents(log: log.log)
        let isPresented = HeldValue(true)
        var chosen: [String] = []
        let passed = Look.returnPressed(
            highlighted: nil,
            items: Self.people,
            isPresented: isPresented.binding,
            events: events
        ) { chosen.append($0.id) }
        #expect(!passed)
        #expect(chosen.isEmpty && log.written.isEmpty && isPresented.value)
        let handled = Look.returnPressed(
            highlighted: 2,
            items: Self.people,
            isPresented: isPresented.binding,
            events: events
        ) { chosen.append($0.id) }
        #expect(handled)
        #expect(chosen == ["meera"])
        #expect(log.written == [Written(.info, "chosen index=2 source=keyboard")])
    }

    @Test("It writes at debug how many rows show, as it shows and as that changes; nothing while closed, never words")
    func shown() {
        let log = ComponentLog()
        let stage = Stage(Self.field().log(log.log))
        stage.show(Self.field(items: Array(Self.people.prefix(2))).log(log.log))
        stage.show(Self.field(isPresented: .constant(false)).log(log.log))
        stage.show(Self.field(items: []).log(log.log))
        #expect(log.written == [Written(.debug, "shown count=3"), Written(.debug, "shown count=2")])
        #expect(!log.written.contains { $0.message.contains("Asha") || $0.message.contains("asha") })
    }

    @Test("As it shows, and as its rows change, VoiceOver hears how many there are; nothing once there are none")
    func announcements() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        for (old, new) in [(0, 3), (3, 3), (3, 2), (2, 0)] {
            Look.announce(from: old, to: new, locale: Self.english, announcer: announcer)
        }
        #expect(heard.words == ["3 suggestions", "2 suggestions"])
    }

    @Test("VoiceOver reads its rows as buttons in a group after the field, and escape closes the list")
    func accessibility() throws {
        let applied = AppliedAccessibilityReading.values(in: Self.field())
        #expect(applied.contains(Look.accessibility))
        #expect(Look.accessibility.element == .container)
        #expect(Look.accessibility.escape != nil)
        let closed = AppliedAccessibilityReading.values(in: Self.field(isPresented: .constant(false)))
        #expect(!closed.contains(Look.accessibility))
        let isPresented = HeldValue(true)
        try DrawnAccessibility(Self.field(isPresented: isPresented.binding)).escape()
        #expect(isPresented.value == false)
        // The row the keyboard highlights, the one Return chooses, reads as selected; with none highlighted, none does.
        func selectedRows(highlighted: Int?) -> Int {
            let panel = CompletionListPanel(items: Self.people, highlighted: highlighted) { _, _ in } row: { person in
                Text(verbatim: person.name)
            }
            return AppliedAccessibilityReading.values(in: panel.frame(width: 320))
                .filter { $0.traits.contains(.isSelected) }
                .count
        }
        #expect(selectedRows(highlighted: 1) == 1)
        #expect(selectedRows(highlighted: nil) == 0)
    }

    @Test(
        "It floats past its field's edge, under it or over it, never over the field, in every theme and direction",
        arguments: [VerticalEdge.bottom, .top], ComponentDirection.directions
    )
    func placement(edge: VerticalEdge, direction: LayoutDirection) throws {
        for family in Theme.Family.allCases {
            let comment = Comment(rawValue: "\(family), \(direction), \(edge)")
            // Where the field is, drawn alone, and where the rows draw once the list shows: a list drawn over the
            // field, or its shadow, can't hide any of the field from this.
            let alone = try ComponentDirection.draw(
                Self.probedField(edge: edge, isPresented: false),
                in: family,
                direction: direction
            )
            let shown = try ComponentDirection.draw(Self.probedField(edge: edge), in: family, direction: direction)
            let field = alone.rows(showing: ComponentDirection.red)
            let rows = shown.rows(showing: ComponentDirection.blue)
            let fieldTop = try #require(field.first, comment)
            let fieldBottom = try #require(field.last, comment)
            let rowsTop = try #require(rows.first, comment)
            let rowsBottom = try #require(rows.last, comment)
            if edge == .bottom {
                #expect(rowsTop > fieldBottom, comment)
            } else {
                #expect(rowsBottom < fieldTop, comment)
            }
        }
    }

    @Test("With more rows than 240 points take, the theme's most, the list ends 240 points past its field")
    func keepsToItsMost() throws {
        // The field in red, the rows in blue.
        let drawn = try Self.probeRows(Self.fieldWithManyRows())
        let fieldBottom = try #require(drawn.red.last)
        // At 2 pixels a point: the first row just past the field, and the last ink 240 points past it, with at most 8
        // for the space between them.
        #expect(try #require(drawn.blue.first) < fieldBottom + 2 * 24, "the first row shows just past the field")
        #expect(try #require(drawn.blue.last) <= fieldBottom + 2 * (240 + 8), "the rows stop 240 points past it")
    }

    @Test("Its most is the completion list tokens', or 240 points as drawn, whatever the theme's density")
    func tokens() throws {
        #expect(Look.maximumHeight(in: ResolvedTheme(theme: .solid, settings: .standard)) == 240)
        #expect(Look.maximumHeight(in: ResolvedTheme(theme: .outlined, settings: .standard)) == 240, "comfortable")
        let lower = Theme.Components(completionList: CompletionListTokens(maximumHeight: 120))
        #expect(Look.maximumHeight(in: ResolvedTheme(theme: .solid, settings: .standard, overrides: lower)) == 120)
        #expect(CompletionListTokens(maximumHeight: 120).overridden(by: CompletionListTokens()).maximumHeight == 120)
        // Drawn, under a part of the app that sets 120 points: the rows stop 120 points past the field.
        let drawn = try Self.probeRows(
            Self.fieldWithManyRows().componentTokens(\.completionList, CompletionListTokens(maximumHeight: 120))
        )
        let fieldBottom = try #require(drawn.red.last)
        #expect(try #require(drawn.blue.last) <= fieldBottom + 2 * (120 + 8))
    }

    @Test("In less room than its rows take, the first rows show inside it, and the last waits past it for a scroll")
    func scrollsInShortRoom() throws {
        let top = try Self.probeRows(Self.shortPanel(highlighted: nil))
        #expect(!top.red.isEmpty && top.red.allSatisfy(Self.shortRoom.contains), "the first row shows inside the room")
        #expect(top.blue.isEmpty, "the last row is past the room, where a scroll reaches it")
    }

    @Test(
        "It draws whole under its field in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around it for an elevated theme's shadow under a menu, which spreads past its blur's radius.
        try ComponentDirection.expectDraws(
            Self.field().padding(72),
            width: 464,
            height: 504,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A row's words in each script show whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            CompletionListPanel(items: [Self.people[0]], highlighted: nil) { _, _ in } row: { _ in
                title
            }
        }
    }

    @Test(
        "Its rows, a face and a name each, stay inside it on a narrow phone, up to the largest text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            CompletionListPanel(items: Self.people, highlighted: 1) { _, _ in } row: { person in
                ListRow(person.name) {
                    Avatar(person.name, size: .small)
                }
            },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
