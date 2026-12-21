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
