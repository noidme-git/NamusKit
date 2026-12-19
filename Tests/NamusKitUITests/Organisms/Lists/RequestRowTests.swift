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
        #expect(Look.namedActions(status: .sent, offered: Self.all) == [.cancel, .remind])
        #expect(Look.namedActions(status: .expired, offered: Self.all) == [.send])
        #expect(Look.namedActions(status: .accepted, offered: Self.all).isEmpty)
        #expect(Look.buttons(status: .received, offered: [.accept]) == [.accept], "only what the app supports")
        #expect(Look.swipeActions(status: .received, offered: Self.all) == [.accept, .decline])
        #expect(Look.swipeActions(status: .sent, offered: [.cancel]) == [.cancel])
    }

    @Test("VoiceOver offers the row's actions by name; its buttons and the row are elements of their own")
    func accessibility() {
        let words = AccessibilityWords(Look.openAccessibility(named: [.cancel, .remind]))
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
        #expect(Look.choose(.accept, id: Self.asha.id, work: RequestActionWork(), events: events) == .run)
        #expect(Look.choose(.decline, id: Self.asha.id, work: RequestActionWork(), events: events) == .confirm)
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

    /// The row ran the app's action at each tap, so a double tap, or Accept then Decline, asked the app twice.
    @Test("A tap while the app performs an action is ignored and written nowhere; once it ends, a tap runs again")
    func repeatedTapIgnored() async throws {
        let log = ComponentLog()
        let events = RequestRowEvents(log: log.log)
        var work = RequestActionWork()
        _ = work.start(.accept)
        #expect(Look.choose(.accept, id: Self.asha.id, work: work, events: events) == nil)
        #expect(Look.choose(.decline, id: Self.asha.id, work: work, events: events) == nil)
        #expect(log.written.isEmpty)

        var performed: [RequestAction] = []
        let row = RequestRow(Self.asha, status: .received, date: Self.moment) {} perform: { action in
            performed.append(action)
        }
        let drawn = DrawnAccessibility(row.frame(width: 360))
        try drawn.activate(named: "Accept")
        try drawn.activate(named: "Accept")
        // The app's action runs in the row's task, which a yield lets run; the next drawing shows it ended.
        for _ in 0..<20 where performed.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        #expect(performed == [.accept], "the second tap came while the first was being performed")
        try drawn.activate(named: "Accept")
        for _ in 0..<20 where performed.count < 2 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(performed == [.accept, .accept], "the next tap after it ended runs")
    }

    /// The row's action couldn't fail: an app had no way to say so, and the person was never told.
    @Test("An action that fails is said under the words and announced, written at error with the identifier redacted")
    func failure() async throws {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let row = RequestRow(Self.asha, status: .sent, date: Self.moment) {} perform: { _ in
            throw FakeRequestFailure.offline
        }
        let drawn = DrawnAccessibility(
            row.frame(width: 360).log(log.log).environment(\.announcer, Announcer { heard.announce($0) })
        )
        try drawn.performAction(named: "Remind")
        for _ in 0..<20 where heard.words.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        #expect(heard.words == ["Couldn't do that. Try again."])
        let failed = Written(.error, "failed action=remind id=<redacted> error=FakeRequestFailure.offline")
        #expect(log.written.contains(failed))
        #expect(log.written.allSatisfy { !$0.message.contains(Self.asha.name) }, "never the name")
    }

    /// The row had nowhere to say that a person who asked looks like one of the person's contacts, or isn't checked.
    @Test("The app's warning shows in the warning tone inside the row's button, so VoiceOver reads it before Accept")
    func warning() throws {
        #expect(Look.warningTone == .warning)
        let warned = RequestRow(
            Self.asha,
            status: .received,
            date: Self.moment,
            warning: Text(verbatim: "Looks like one of your contacts")
        ) {} perform: { _ in }
        let plain = RequestRow(Self.asha, status: .received, date: Self.moment) {} perform: { _ in }
        let applied = AppliedAccessibilityReading.values(in: warned.frame(width: 360))
        let unwarned = AppliedAccessibilityReading.values(in: plain.frame(width: 360))
        // Other parts of the row are caption labels too, such as a badge's words: the warning adds one.
        let captions = applied.indices.filter { applied[$0] == CaptionLabelStyle.accessibility }
        #expect(captions.count == unwarned.count { $0 == CaptionLabelStyle.accessibility } + 1, "the warning shows")
        let accept = try #require(applied.firstIndex { AccessibilityWords($0).label == "Accept" })
        #expect(captions.allSatisfy { $0 < accept }, "inside the row's button, which VoiceOver reads before Accept")
    }

    /// At accessibility text sizes the picture, Accept and Decline took most of a narrow row, and squeezed the name.
    @Test("At accessibility text sizes Accept and Decline sit under the words, which keep the row's width")
    func stacking() {
        #expect(!Look.stacksControls(in: ResolvedTheme(theme: .solid, settings: .standard)))
        var large = AccessibilityPreferences.standard
        large.dynamicTypeSize = .accessibility3
        #expect(Look.stacksControls(in: ResolvedTheme(theme: .solid, settings: large)))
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
