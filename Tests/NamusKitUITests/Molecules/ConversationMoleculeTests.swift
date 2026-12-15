import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The small conversation molecules: a message's time line and the notices between messages. Their tokens are checked
/// with those of someone typing and the way back to the newest message, whose other tests are in
/// ``ConversationOrganismTests``.
@MainActor
struct ConversationMoleculeTests {
    @Test("A time line shows its flags from the leading edge, protected first, each named; edited in words")
    func timestampFlags() {
        let all: TimestampLine.Flags = [.edited, .starred, .pinned, .disappearing, .protected]
        let symbols = TimestampLineLook.symbols(for: all)
        #expect(symbols.map(\.systemImage) == ["lock.fill", "timer", "pin.fill", "star.fill"])
        #expect(symbols.map { BuiltStrings.string($0.name, in: Locale(identifier: "en_IN")) }
            == ["Protected", "Disappearing", "Pinned", "Starred"])
        #expect(TimestampLineLook.symbols(for: [.edited]).isEmpty)
        #expect(TimestampLineLook.symbols(for: [.starred]).map(\.systemImage) == ["star.fill"])
    }

    @Test("A time line is one element joining its parts' words; over media it takes the surface's colour")
    func timestampLook() {
        #expect(TimestampLineLook.accessibility.element == .combined)
        let onBubble = TimestampLineLook(textRole: .caption, isOnMedia: false)
        let onMedia = TimestampLineLook(textRole: .caption, isOnMedia: true)
        #expect(onBubble.text.coloring == .secondary)
        #expect(onBubble.symbolColoring == .neutral)
        #expect(onMedia.text.coloring == .inherited)
        #expect(onMedia.symbolColoring == .inherited)
        #expect(onBubble.text.usesMonospacedDigits)
    }

    @Test("A notice's words are one element, a day's a heading; the notice keeps its action a button of its own")
    func noticeWords() {
        #expect(InlineNoticeLook.accessibility.element == .container)
        #expect(InlineNoticeLook.wordsAccessibility(isDay: false).traits == [])
        #expect(InlineNoticeLook.wordsAccessibility(isDay: true).traits == .isHeader)
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(InlineNoticeLook.shape(.band, in: theme) == .rectangle)
        #expect(InlineNoticeLook.shape(.pill, in: theme) == theme.corners.smallControl)
    }

    @Test("A tap on a notice's action writes it and runs it; the notice's words are never written")
    func noticeAction() {
        let sink = InMemoryLogSink()
        let ran = HeldValue(false)
        let action = InlineNotice.Action(String("Kq3 secret")) { ran.value = true }
        InlineNotice.perform(action, events: InlineNoticeEvents(log: Log(category: "app", sink: sink)))
        #expect(ran.value)
        #expect(sink.entries.map(\.message) == ["actionTapped"])
        #expect(sink.entries.allSatisfy { $0.level == .info && $0.category == "ui.inline-notice" })
    }

    /// Its words are wide and its action narrow, so words and action lined up in the middle don't line up at an edge
    /// too. It holds before and after the notice's own stack moves to `sideBySideLayout`, which waits for a merge.
    @Test(
        "A notice's action sits after its words, and under them, centred, at accessibility text sizes",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func noticeActionReflows(family: Theme.Family, direction: LayoutDirection) throws {
        func placement(at textSize: DynamicTypeSize) throws -> PartPlacement {
            let notice = InlineNotice(
                ComponentDirection.probe(ComponentDirection.red, squares: 6),
                action: InlineNotice.Action(ComponentDirection.probe(ComponentDirection.blue, squares: 1)) {}
            )
            .environment(\.dynamicTypeSize, textSize)
            return try PartPlacement.of(
                ComponentDirection.blue,
                against: ComponentDirection.red,
                in: try ComponentDirection.draw(notice, in: family, direction: direction),
                direction: direction,
                tolerance: PartPlacement.textTolerance
            )
        }
        let beside = try placement(at: .large)
        #expect(beside == .after, "\(family), \(direction): \(beside)")
        let stacked = try placement(at: .accessibility1)
        #expect(stacked == .below(.center), "\(family), \(direction): \(stacked)")
    }

    @Test("Their tokens change the theme's for them alone, and the log names each one a part of the app overrides")
    func tokens() {
        #expect(TimestampLineTokens().resolvedTextRole == .caption)
        #expect(TypingIndicatorTokens().resolvedAvatarSize == .small)
        #expect(JumpButtonTokens().resolvedBadgeTone == .accent)
        #expect(JumpButtonTokens().resolvedControlSize == .regular)
        #expect(JumpButtonTokens(badgeTone: .danger).overridden(by: JumpButtonTokens(controlSize: .large))
            == JumpButtonTokens(badgeTone: .danger, controlSize: .large))
        let components = Theme.Components(
            timestampLine: TimestampLineTokens(textRole: .footnote),
            inlineNotice: InlineNoticeTokens(textRole: .footnote),
            typingIndicator: TypingIndicatorTokens(avatarSize: .medium),
            jumpButton: JumpButtonTokens(badgeTone: .danger)
        )
        #expect(components.overriddenNames == ["timestampLine", "inlineNotice", "typingIndicator", "jumpButton"])
    }
}
