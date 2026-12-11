import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The small conversation molecules: a message's time line, the notices between messages, someone typing, and the way
/// back to the newest message.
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

    @Test("Someone typing is one element read by the app's words; a literal, a resource or a string is announced")
    func typingWords() {
        let accessibility = TypingIndicatorLook.accessibility(label: Text(verbatim: "Ada is typing"))
        #expect(accessibility.element == .ignoringParts)
        #expect(accessibility.spokenGivenLabel == "Ada is typing")
        let english = Locale(identifier: "en_IN")
        #expect(TypingIndicatorLook.announcement(.plain("Ada is typing"), in: english) == "Ada is typing")
        #expect(TypingIndicatorLook.announcement(nil, in: english) == nil)
        // The usual call, a literal or an interpolation, is announced; only a key or a `Text` keeps it quiet.
        let name = "Ada"
        #expect(TypingIndicator("Ada is typing").speaksLabel)
        #expect(TypingIndicator("\(name) is typing").speaksLabel)
        #expect(TypingIndicator(LocalizedStringResource("Ada is typing")).speaksLabel)
        #expect(TypingIndicator(String("Ada is typing")).speaksLabel)
        #expect(!TypingIndicator(LocalizedStringKey("Ada is typing")).speaksLabel)
        #expect(!TypingIndicator(Text(verbatim: "Ada is typing")).speaksLabel)
    }

    @Test("Someone typing writes that it's shown, announces once, and writes that it's hidden; never who")
    func typingLogs() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        func indicator(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                TypingIndicator(String("Kq3 secret is typing"), author: "Kq3 secret")
            }
            .log(log)
        }
        let stage = Stage(indicator(isShown: true))
        stage.show(indicator(isShown: false))
        let own = sink.entries.filter { $0.category == TypingIndicatorEvents.category }
        #expect(own.map(\.message) == ["shown", "announced", "hidden"])
        #expect(own.allSatisfy { $0.level == .debug && !$0.message.contains("Kq3") })
    }

    @Test("The jump button adds \"3 new\" to its name when there's a count, and nothing without one")
    func jumpWords() {
        #expect(JumpButtonLook.accessibility(newCount: 3).englishValue == "3 new")
        #expect(JumpButtonLook.accessibility(newCount: 0).value == nil)
        #expect(BuiltStrings.string(JumpButtonLook.name, in: Locale(identifier: "en_IN")) == "Scroll to newest")
    }

    @Test("The jump button's name is the one Voice Control answers to, and it takes taps over the minimum area")
    func jumpTarget() {
        let applied = AppliedAccessibilityReading.values(in: JumpButton(newCount: 2) {})
        #expect(applied.contains { $0.inputLabels.first?.spokenEnglish == "Scroll to newest" })
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains { $0.value?.english == "2 new" })
        // The count's badge is left out through the kit's seam: the button's value already says it.
        #expect(applied.contains(.hidden))
        #expect(!AppliedAccessibilityReading.values(in: JumpButton {}).contains(.hidden))
    }

    @Test("A tap on the jump button writes whether there were new items, never how many")
    func jumpLogs() {
        let sink = InMemoryLogSink()
        let events = JumpButtonEvents(log: Log(category: "app", sink: sink))
        let taps = HeldValue(0)
        JumpButton.tap(newCount: 42, events: events) { taps.value += 1 }
        JumpButton.tap(newCount: 0, events: events) { taps.value += 1 }
        #expect(taps.value == 2)
        #expect(sink.entries.map(\.message) == ["tapped hadNew=true", "tapped hadNew=false"])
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
