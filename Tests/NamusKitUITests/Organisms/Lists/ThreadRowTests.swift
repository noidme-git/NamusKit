import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ThreadRowTests {
    static let date = Date(timeIntervalSince1970: 1_796_000_000)
    static let every = Set(ThreadAction.allCases)

    /// A conversation with three unread, the last of them the other person's words.
    static let unread = ThreadSummary(
        id: "t1",
        title: "Asha Rao",
        lastItem: .init(excerpt: Text(verbatim: "See you at 5"), date: date),
        unreadCount: 3
    )

    /// A conversation the person read, pinned and muted, whose last item they sent.
    static let quiet = ThreadSummary(
        id: "t2",
        title: "Family",
        isGroup: true,
        lastItem: .init(kind: .photo, author: Text(verbatim: "You"), date: date, status: .read),
        isMuted: true,
        isPinned: true
    )

    static func row(
        _ thread: ThreadSummary,
        actions: Set<ThreadAction> = every,
        perform: @escaping (ThreadAction) -> Void = { _ in }
    ) -> some View {
        ThreadRow(thread, actions: actions) {} perform: { action in
            perform(action)
        }
        .frame(width: 360)
    }

    @Test("Each action shows where it applies: read or unread and pin first, archive, mute and delete at the end")
    func placement() {
        let unread = ThreadRowLook.placement(Self.every, for: Self.unread)
        #expect(unread.leading == [.markRead, .pin])
        #expect(unread.trailing == [.archive, .mute, .delete])
        #expect(unread.menu == [.markRead, .pin, .mute, .archive, .delete])
        let quiet = ThreadRowLook.placement(Self.every, for: Self.quiet)
        #expect(quiet.leading == [.markUnread, .unpin])
        #expect(quiet.trailing == [.archive, .unmute, .delete])
        #expect(quiet.menu == [.markUnread, .unpin, .unmute, .archive, .delete])
        let some = ThreadRowLook.placement([.archive, .pin, .unpin], for: Self.unread)
        #expect(some.leading == [.pin])
        #expect(some.trailing == [.archive])
        #expect(some.menu == [.pin, .archive], "only what the app offers")
        let marked = ThreadSummary(id: "t3", title: "Ravi", isMarkedUnread: true)
        #expect(ThreadRowLook.placement(Self.every, for: marked).leading.first == .markRead, "marked unread is unread")
        #expect(ThreadRowLook.placement([], for: Self.unread).menu.isEmpty)
    }

    @Test("A full trailing swipe archives or mutes, and never deletes: where Delete comes first, it runs nothing")
    func fullSwipe() {
        #expect(ThreadRowLook.placement(Self.every, for: Self.unread).allowsFullTrailingSwipe, "archives")
        #expect(ThreadRowLook.placement([.mute, .delete], for: Self.unread).allowsFullTrailingSwipe, "mutes")
        #expect(!ThreadRowLook.placement([.pin, .delete], for: Self.unread).allowsFullTrailingSwipe)
        #expect(
            !ThreadRowLook.placement([.mute, .delete], for: Self.quiet).allowsFullTrailingSwipe,
            "Mute doesn't apply to a muted conversation, which leaves Delete first"
        )
    }

    @Test("A tap opens the conversation, and each action runs the app's: written at info, never who or what it holds")
    func actions() {
        let log = ComponentLog()
        let events = ThreadRowEvents(log: log.log)
        var opened = 0
        var performed: [ThreadAction] = []
        ThreadRowLook.open("t1", events: events) { opened += 1 }
        ThreadRowLook.perform(.archive, from: .swipe, events: events) { performed.append($0) }
        ThreadRowLook.perform(.unmute, from: .action, events: events) { performed.append($0) }
        ThreadRowLook.perform(.markUnread, from: .menu, events: events) { performed.append($0) }
        #expect(opened == 1)
        #expect(performed == [.archive, .unmute, .markUnread])
        #expect(log.written == [
            Written(.info, "opened id=<redacted>"),
            Written(.info, "swipeAction kind=archive source=swipe"),
            Written(.info, "swipeAction kind=unmute source=action"),
            Written(.info, "contextAction kind=markUnread")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == ThreadRowEvents.category })
        #expect(!log.written.contains { $0.message.contains("t1") })
    }

    @Test("The second line says who is composing, else the draft, else the last item, else nothing")
    func preview() {
        var thread = Self.unread
        #expect(ThreadRowLook.preview(of: thread) == .item(Self.unread.lastItem!))
        thread.draft = Text(verbatim: "Call me")
        #expect(ThreadRowLook.preview(of: thread) == .draft(Text(verbatim: "Call me")))
        thread.presence = .composing(.audio)
        #expect(ThreadRowLook.preview(of: thread) == .composing(.audio))
        thread.presence = .online
        thread.draft = nil
        thread.lastItem = nil
        #expect(ThreadRowLook.preview(of: thread) == .nothing)
        var group = Self.quiet
        group.presence = .online
        #expect(ThreadRowLook.preview(of: group) == .item(Self.quiet.lastItem!), "a group is never online itself")
        group.presence = .composing(.text)
        #expect(ThreadRowLook.preview(of: group) == .composing(.text), "a member composing shows in words")
    }

    @Test("Its words: what's composed, a draft, the last item's author, and its marks, each named for VoiceOver")
    func words() {
        #expect(String(localized: ThreadRowLook.composingWords(.text)) == "typing…")
        #expect(String(localized: ThreadRowLook.composingWords(.audio)) == "recording audio…")
        #expect(String(localized: ThreadRowLook.composingWords(.media)) == "sending a photo or file…")
        #expect(ThreadRowLook.draft(Text(verbatim: "Call me")).spokenWords == "Draft: Call me")
        #expect(ThreadRowLook.authored(Text(verbatim: "You"), Text(verbatim: "Hi")).spokenWords == "You: Hi")
        #expect(AccessibilityWords(ThreadRowLook.unreadAccessibility(Self.unread)!).label == "3 unread")
        let marked = ThreadSummary(id: "t3", title: "Ravi", isMarkedUnread: true)
        #expect(AccessibilityWords(ThreadRowLook.unreadAccessibility(marked)!).label == "Unread")
        #expect(ThreadRowLook.unreadAccessibility(Self.quiet) == nil)
        #expect(AccessibilityWords(ThreadRowLook.mutedAccessibility).label == "Muted")
        #expect(AccessibilityWords(ThreadRowLook.pinnedAccessibility).label == "Pinned")
        #expect(AccessibilityWords(ThreadRowLook.mentionAccessibility).label == "Mentions you")
        let names = ThreadAction.allCases.map { String(localized: $0.title) }
        #expect(names == ["Mark as Read", "Mark as Unread", "Pin", "Unpin", "Mute", "Unmute", "Archive", "Delete"])
    }

    @Test("VoiceOver reads one button, its marks by name, the menu's actions its own; Voice Control knows it by name")
    func accessibility() throws {
        let row = ThreadRowLook.accessibility(title: "Asha Rao", actions: [.markRead, .pin, .archive])
        #expect(AccessibilityWords(row).actionNames == ["Mark as Read", "Pin", "Archive"])
        #expect(AccessibilityWords(row).inputLabels == ["Asha Rao"], "Voice Control answers to the conversation's name")
        #expect(ThreadRowLook.accessibility(title: "Asha Rao", actions: []).actions.isEmpty)
        let unread = AppliedAccessibilityReading.values(in: Self.row(Self.unread))
        let menu: [ThreadAction] = [.markRead, .pin, .mute, .archive, .delete]
        #expect(unread.contains(ThreadRowLook.accessibility(title: "Asha Rao", actions: menu)))
        #expect(unread.contains(ThreadRowLook.unreadAccessibility(Self.unread)!))
        #expect(unread.contains(ThreadRowLook.leadingAccessibility), "the picture's Online after the row's words")
        #expect(ThreadRowLook.leadingAccessibility.sortPriority < 0)
        let quiet = AppliedAccessibilityReading.values(in: Self.row(Self.quiet))
        #expect(quiet.contains(ThreadRowLook.mutedAccessibility))
        #expect(quiet.contains(ThreadRowLook.pinnedAccessibility))
        #expect(quiet.contains(ThreadRowLook.itemAccessibility(Self.quiet.lastItem!)))
        var mention = Self.unread
        mention.mentionsYou = true
        #expect(AppliedAccessibilityReading.values(in: Self.row(mention)).contains(ThreadRowLook.mentionAccessibility))
    }

    @Test("VoiceOver's actions run the app's, as a swipe does in a list")
    func voiceOverActions() throws {
        var performed: [ThreadAction] = []
        let drawn = DrawnAccessibility(Self.row(Self.quiet) { performed.append($0) })
        try drawn.performAction(named: "Unpin")
        try drawn.performAction(named: "Delete")
        #expect(performed == [.unpin, .delete])
        #expect(throws: DrawnAccessibility.Missing.self) {
            try DrawnAccessibility(Self.row(Self.quiet, actions: [])).performAction(named: "Delete")
        }
    }

    @Test("Drawing it writes nothing: only what people do is written")
    func silentWhileShown() {
        let log = ComponentLog()
        let stage = Stage(Self.row(Self.unread).log(log.log))
        stage.show(Self.row(Self.unread).log(log.log))
        #expect(log.sink.entries.filter { $0.category == ThreadRowEvents.category }.isEmpty)
    }

    @Test(
        "The last item's words start after the picture, at the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let thread = ThreadSummary(
            id: "probe",
            title: "Probe",
            lastItem: .init(excerpt: ComponentDirection.probe(ComponentDirection.red), date: Self.date),
            unreadCount: 2
        )
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: ThreadRow(thread) {}.frame(width: 360),
            family: family,
            direction: direction
        )
    }

    @Test(
        "The last item's words in each script show whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // Two lines at the default size, by design, as a conversation list cuts what was said last, which iOS's text
        // fills with less than the long title on a narrow phone: the short label there, and the long title at the
        // largest sizes, where the last item takes every line.
        let words = textSize.isAccessibilitySize ? sample.title : sample.label
        try ComponentScripts.checkNarrowTitle(words, textSize: textSize) { excerpt in
            ThreadRow(
                ThreadSummary(
                    id: "one",
                    title: sample.name,
                    lastItem: .init(excerpt: excerpt, date: Self.date),
                    unreadCount: 4,
                    isPinned: true
                )
            ) {}
        }
    }

    @Test("Its spacing and its picture's size come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ThreadRowMetrics(ThreadRowTokens(), in: theme)
        #expect(standard.spacing == theme.spacing.medium)
        #expect(standard.avatarSize == .large)
        let custom = ThreadRowMetrics(ThreadRowTokens(spacing: 6, avatarSize: .medium), in: theme)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.avatarSize == .medium)
    }
}
