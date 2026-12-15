import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct NotificationRowTests {
    typealias Written = LogCoverageTests.Written

    static let date = Date(timeIntervalSince1970: 1_796_000_000)

    static func row(
        isUnread: Bool = true,
        onOpen: @escaping () -> Void = {},
        onDelete: (() -> Void)? = nil
    ) -> some View {
        NotificationRow(Text(verbatim: "Meera replied to your comment"), id: "n1", date: date, isUnread: isUnread) {
            Avatar("Meera")
        } onOpen: {
            onOpen()
        } onDelete: {
            onDelete?()
        }
        .frame(width: 360)
    }

    @Test("A tap opens what it's about, and deleting removes it: each written at info, its identifier redacted")
    func openAndDelete() {
        let log = ComponentLog()
        let events = NotificationRowEvents(log: log.log)
        var opened = 0
        var deleted = 0
        NotificationRowLook.open("n1", events: events) { opened += 1 }
        NotificationRowLook.delete("n1", events: events) { deleted += 1 }
        #expect(opened == 1)
        #expect(deleted == 1)
        #expect(log.written == [Written(.info, "opened id=<redacted>"), Written(.info, "deleted id=<redacted>")])
        #expect(!log.written.contains { $0.message.contains("n1") })
    }

    @Test("VoiceOver reads one button, Unread first while it is, with Delete among its actions where it can be deleted")
    func words() {
        let marker = NotificationRowLook.unreadAccessibility
        #expect(AccessibilityWords(marker).label == "Unread")
        #expect(marker.element == .ignoringParts)
        #expect(marker.sortPriority == 1, "read before the sentence in the row's one element")
        let deletable = NotificationRowLook.accessibility(canDelete: true)
        #expect(AccessibilityWords(deletable).actionNames == ["Delete"])
        #expect(NotificationRowLook.accessibility(canDelete: false).actions.isEmpty)
        let unread = AppliedAccessibilityReading.values(in: Self.row(isUnread: true))
        #expect(unread.contains(marker))
        #expect(unread.contains(NotificationRowLook.leadingAccessibility), "the sentence names who or what it's about")
        let read = AppliedAccessibilityReading.values(in: Self.row(isUnread: false))
        #expect(!read.contains(marker))
    }

    @Test("VoiceOver's Delete action deletes it, as a swipe does in a list")
    func deleteAction() throws {
        var deleted = false
        let drawn = DrawnAccessibility(Self.row(onDelete: { deleted = true }))
        try drawn.performAction(named: "Delete")
        #expect(deleted)
        let confirmed = Text(verbatim: "Your booking for Saturday is confirmed")
        let fixed = NotificationRow(confirmed, id: "n2", date: Self.date, isUnread: false) {
            EmptyView()
        } onOpen: {}
        #expect(throws: DrawnAccessibility.Missing.self) {
            try DrawnAccessibility(fixed).performAction(named: "Delete")
        }
    }

    @Test(
        "Who or what it's about comes first, then the sentence, from the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let sentence = ComponentDirection.probe(ComponentDirection.blue)
        let row = NotificationRow(sentence, id: "n1", date: Self.date, isUnread: true) {
            ComponentDirection.probe(ComponentDirection.red)
        } onOpen: {}
        .frame(width: 360)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: row,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(row, width: 360, height: 120, family: family, direction: direction)
    }

    @Test(
        "Its sentence in each script shows whole, wrapping at the largest sizes, with a thumbnail beside or under it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { sentence in
            NotificationRow(sentence, id: "n1", date: Self.date, isUnread: true, thumbnail: ImageReference(id: "p")) {
                Avatar("Meera")
            } onOpen: {}
        }
    }

    @Test("A thumbnail sits beside the sentence, and under it where the theme stacks content at large text sizes")
    func thumbnailPlace() {
        let regular = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(!NotificationRowLook.stacksThumbnail(in: regular))
        var large = AccessibilityPreferences.standard
        large.dynamicTypeSize = .accessibility3
        #expect(NotificationRowLook.stacksThumbnail(in: ResolvedTheme(theme: .solid, settings: large)))
    }

    @Test("Its spacing and its thumbnail's side come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = NotificationRowMetrics(NotificationRowTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.small)
        #expect(standard.thumbnailSide == theme.sizes.controlSide(.extraLarge))
        let custom = NotificationRowMetrics(NotificationRowTokens(spacing: 4, thumbnailSide: 56), in: theme)
        #expect(custom.spacing == TokenSafety.length((4 * theme.density.scale).rounded()))
        #expect(custom.thumbnailSide == TokenSafety.length((56 * theme.density.scale).rounded()))
    }
}
