import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct RequestRowTests {
    static let all = Set(RequestAction.allCases)
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    static let asha = ProfileSummary(
        id: "p1",
        name: "Asha",
        age: 29,
        photos: [.visible(id: "first", image: ImageReference(id: "photo"))],
        verifications: [.photo]
    )
    private typealias Look = RequestRowLook
    private typealias Written = LogCoverageTests.Written

    @Test("A name reads with the age after it, where there is one")
    func nameAndAge() {
        #expect(Self.asha.nameAndAge.spokenWords == "Asha, 29")
        #expect(ProfileSummary(id: "p2", name: "Ravi").nameAndAge.spokenWords == "Ravi")
    }

    /// A concealed first photo left the picture with the initials, though a later photo was one the person may see.
    @Test("The picture shows the first photo the person may see; a concealed one never reaches the screen")
    func photo() {
        #expect(Self.asha.firstVisiblePhoto == ImageReference(id: "photo"))
        let concealedFirst = ProfileSummary(
            id: "p2",
            name: "Ravi",
            photos: [.concealed(id: "first", preview: ImageReference(id: "blurred")), .visible(
                id: "second",
                image: ImageReference(id: "second")
            )]
        )
        #expect(concealedFirst.firstVisiblePhoto == ImageReference(id: "second"), "never the blurred preview")
        let allConcealed = ProfileSummary(
            id: "p3",
            name: "Meera",
            photos: [.concealed(id: "first", preview: ImageReference(id: "blurred"))]
        )
        #expect(allConcealed.firstVisiblePhoto == nil, "the initials stay")
        #expect(ProfileSummary(id: "p4", name: "Kavya").firstVisiblePhoto == nil)
    }

    @Test("A request received shows Accept and Decline as buttons; the others' actions are the row's, by name")
    func actionsByStatus() {
        #expect(Look.buttons(status: .received, offered: Self.all) == [.accept, .decline])
        #expect(Look.namedActions(status: .received, offered: Self.all).isEmpty, "the buttons are their own")
        #expect(Look.buttons(status: .sent, offered: Self.all).isEmpty)
        #expect(Look.namedActions(status: .sent, offered: Self.all) == [.withdraw, .remind])
        #expect(Look.namedActions(status: .expired, offered: Self.all) == [.send])
        #expect(Look.namedActions(status: .accepted, offered: Self.all).isEmpty)
        #expect(Look.buttons(status: .received, offered: [.accept]) == [.accept], "only what the app supports")
        #expect(Look.swipeActions(status: .received, offered: Self.all) == [.accept, .decline])
        #expect(Look.swipeActions(status: .sent, offered: [.withdraw]) == [.withdraw])
    }

    @Test("VoiceOver offers the row's actions by name; its buttons and the row are elements of their own")
    func accessibility() {
        let words = AccessibilityWords(Look.openAccessibility(named: [.withdraw, .remind]))
        #expect(words.actionNames == ["Withdraw", "Remind"])
        #expect(Look.openAccessibility(named: []).actions.isEmpty)
        #expect(Look.accessibility.element == .container, "the row, then Accept and Decline")
        #expect(AccessibilityWords(Look.newAccessibility).label == "Unread")
        #expect(Look.newAccessibility.sortPriority > 0, "read before the name")
        let row = RequestRow(Self.asha, status: .received, date: Self.moment, isNew: true) {} perform: { _ in }
        let applied = AppliedAccessibilityReading.values(in: row.frame(width: 360))
        #expect(applied.contains(Look.accessibility))
        #expect(applied.contains(Look.newAccessibility))
        #expect(applied.contains(Look.openAccessibility(named: [])))
    }

    @Test("Opening writes at info with the identifier redacted; an action writes its name; declining asks first")
    func events() {
        let log = ComponentLog()
        let events = RequestRowEvents(log: log.log)
        var opened = 0
        Look.open(Self.asha.id, events: events) { opened += 1 }
        #expect(opened == 1)
        #expect(Look.choose(.accept, id: Self.asha.id, events: events) == .run)
        #expect(Look.choose(.decline, id: Self.asha.id, events: events) == .confirm)
        events.declineConfirmed(id: Self.asha.id)
        events.declineCancelled(id: Self.asha.id)
        #expect(log.written == [
            Written(.info, "opened id=<redacted>"),
            Written(.info, "tapped action=accept id=<redacted>"),
            Written(.info, "tapped action=decline id=<redacted>"),
            Written(.info, "declineConfirmed id=<redacted>"),
            Written(.info, "declineCancelled id=<redacted>")
        ])
    }

    @Test(
        "It draws in each direction, in every theme, with its buttons and without",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            RequestRow(Self.asha, status: .received, date: Self.moment, detail: Text(verbatim: "Wants to connect")) {
            } perform: { _ in },
            width: 360,
            height: 120,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            RequestRow(Self.asha, status: .accepted, date: Self.moment) {} perform: { _ in },
            width: 360,
            height: 120,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A name and the app's words in each script show whole on a narrow phone, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { detail in
            RequestRow(Self.asha, status: .received, date: Self.moment, detail: detail) {} perform: { _ in }
        }
        try ComponentScripts.expectInside(
            RequestRow(
                ProfileSummary(id: "p4", name: sample.label, age: 31),
                status: .sent,
                date: Self.moment,
                detail: Text(verbatim: sample.title)
            ) {} perform: { _ in },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its spacing and picture size come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = RequestRowMetrics(RequestRowTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.medium)
        #expect(standard.avatarSize == .large)
        let custom = RequestRowMetrics(RequestRowTokens(spacing: 20, avatarSize: .medium), in: theme)
        #expect(custom.spacing == TokenSafety.length((20 * theme.density.scale).rounded()))
        #expect(custom.avatarSize == .medium)
    }
}
