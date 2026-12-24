import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The reactions under a message, and the row of quick reactions over one.
@MainActor
struct ReactionTests {
    @Test("The strip shows the most given first, ties in the app's order, none with no one, and counts the rest")
    func arranging() {
        let reactions = [
            ReactionSummary(.emoji("😂"), count: 2),
            ReactionSummary(.emoji("👍"), count: 5),
            ReactionSummary(.emoji("🙏"), count: 0),
            ReactionSummary(.emoji("🎉"), count: 2),
            ReactionSummary(.emoji("😮"), count: 1)
        ]
        let shown = ReactionStripLook.arranged(reactions, maximumShown: 3)
        #expect(shown.reactions.map(\.content) == [.emoji("👍"), .emoji("😂"), .emoji("🎉")])
        #expect(shown.overflow == 1)
        let all = ReactionStripLook.arranged(reactions, maximumShown: 10)
        #expect(all.reactions.count == 4)
        #expect(all.overflow == 0)
        // A maximum below one still shows one.
        #expect(ReactionStripLook.arranged(reactions, maximumShown: 0).reactions.count == 1)
    }

    @Test("VoiceOver reads a group named Reactions; each reaction its emoji, then \"3\" or \"3, including you\"")
    func stripWords() {
        let group = ReactionStripLook.accessibility
        #expect(group.element == .container)
        #expect(group.englishLabel == "Reactions")
        let yours = ReactionStripLook.accessibility(of: ReactionSummary(.emoji("👍"), count: 3, includesYou: true))
        #expect(yours.element == .ignoringParts)
        #expect(yours.label.words?.spokenEnglish == "👍")
        #expect(yours.englishValue == "3, including you")
        #expect(yours.inputLabels.map(\.spokenEnglish) == ["👍"])
        let theirs = ReactionStripLook.accessibility(of: ReactionSummary(.emoji("😂"), count: 1_204))
        #expect(theirs.englishValue == "1,204")
        let symbol = ReactionSummary(.symbol(systemImage: "heart.fill", title: Text(verbatim: "Love")), count: 2)
        #expect(ReactionStripLook.accessibility(of: symbol).label.words?.spokenEnglish == "Love")
    }

    @Test("\"+2\" reads \"2 more\", a button only where the app shows them all")
    func overflowWords() {
        let button = ReactionStripLook.overflowAccessibility(2, isButton: true)
        #expect(button.englishLabel == "2 more")
        #expect(button.traits == .isButton)
        #expect(button.inputLabels.map(\.english) == ["2 more"])
        let count = ReactionStripLook.overflowAccessibility(2, isButton: false)
        #expect(count.traits == [])
        #expect(count.inputLabels.isEmpty)
        #expect(BuiltStrings.string(KitWords.overflow(2), in: Locale(identifier: "en_IN")) == "+2")
    }

    @Test("A tap on a reaction hands its identifier to the app and writes its place and whether it's yours, only")
    func stripTap() {
        let sink = InMemoryLogSink()
        let tapped = HeldValue<ReactionSummary.ID?>(nil)
        let reaction = ReactionSummary(.emoji("Kq3"), count: 7, includesYou: true)
        ReactionStrip.tap(reaction, at: 2, events: ReactionStripEvents(log: Log(category: "app", sink: sink))) {
            tapped.value = $0
        }
        #expect(tapped.value == reaction.id)
        #expect(sink.entries.map(\.message) == ["tapped index=2 isYours=true"])
        #expect(sink.entries.allSatisfy { $0.category == "ui.reaction-strip" && !$0.message.contains("Kq3") })
    }

    @Test("Each reaction is a button taking taps over the minimum area, in a group")
    func stripTargets() {
        let strip = ReactionStrip([ReactionSummary(.emoji("👍"), count: 3)], onTap: { _ in })
        let applied = AppliedAccessibilityReading.values(in: strip)
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains { $0.element == .container && $0.englishLabel == "Reactions" })
    }

    @Test("Each quick reaction reads \"React with\" its emoji, selected while it's yours, and Voice Control answers")
    func pickerWords() {
        let chosen = ReactionPickerLook.accessibility(of: .emoji("❤️"), isChosen: true)
        #expect(chosen.spokenGivenLabel == "React with ❤️")
        #expect(chosen.traits == .isSelected)
        #expect(chosen.inputLabels.map(\.spokenEnglish) == ["React with ❤️", "❤️"])
        let like = ReactionSummary.Content.symbol(systemImage: "hand.thumbsup", title: Text(verbatim: "Like"))
        let other = ReactionPickerLook.accessibility(of: like, isChosen: false)
        #expect(other.spokenGivenLabel == "React with Like")
        #expect(other.traits == [])
        #expect(BuiltStrings.string(ReactionPickerLook.more, in: Locale(identifier: "en_IN")) == "More reactions")
    }

    @Test("Choosing a reaction sets it; choosing it again takes it back; each written by its place, never the emoji")
    func choosing() {
        let sink = InMemoryLogSink()
        let events = ReactionPickerEvents(log: Log(category: "app", sink: sink))
        let selection = HeldValue<ReactionSummary.Content?>(nil)
        ReactionPicker.choose(.emoji("Kq3"), at: 1, in: selection.binding, events: events)
        #expect(selection.value == .emoji("Kq3"))
        ReactionPicker.choose(.emoji("👍"), at: 0, in: selection.binding, events: events)
        #expect(selection.value == .emoji("👍"))
        ReactionPicker.choose(.emoji("👍"), at: 0, in: selection.binding, events: events)
        #expect(selection.value == nil)
        #expect(sink.entries.map(\.message) == ["chosen index=1", "chosen index=0", "removed"])
    }

    /// The picker played its haptic on every change of the selection, so a reaction the app brought from another
    /// device, or took back after it failed to send, buzzed with no touch. A person's choice, by a tap or VoiceOver's
    /// activation, which take one path, plays it.
    @Test("A reaction a person chooses plays the haptic, as VoiceOver's activation makes it; one the app sets, none")
    func pickerHapticFollowsThePerson() async throws {
        let mine = HeldValue<ReactionSummary.Content?>(nil)
        func picker() -> some View {
            ReactionPicker([.emoji("👍"), .emoji("❤️")], selection: mine.binding) {}
        }
        let drawn = DrawnAccessibility(picker())
        #expect(drawn.appliedHaptics == [.selection])
        mine.value = .emoji("❤️")
        drawn.show(picker())
        mine.value = nil
        drawn.show(picker())
        #expect(drawn.playedHaptics.isEmpty, "the app reacted, then took it back: nothing a person did")
        try drawn.activate { $0 == ReactionPickerLook.accessibility(of: .emoji("👍"), isChosen: false) }
        await settle()
        drawn.draw()
        #expect(mine.value == .emoji("👍"))
        #expect(drawn.playedHaptics == [.selection], "the person's own choice")
    }

    @Test("Each quick reaction takes taps over the minimum area; the row is a group of buttons")
    func pickerTargets() {
        let picker = ReactionPicker([.emoji("👍"), .emoji("😂")], selection: .constant(nil)) {}
        let applied = AppliedAccessibilityReading.values(in: picker)
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(ReactionPickerLook.accessibility))
        #expect(applied.contains { $0.inputLabels.first?.spokenEnglish == "More reactions" })
    }

    /// The choices were known by their place in the row, so a choice the app moved took another's button, with the
    /// keyboard's focus or VoiceOver's on it. Known by the reaction, a reaction given twice would share one identity.
    @Test("A reaction the app gives twice, the same emoji or the same symbol, is offered once, where it first comes")
    func repeatedChoices() {
        let like = ReactionSummary.Content.symbol(systemImage: "hand.thumbsup", title: Text(verbatim: "Like"))
        let love = ReactionSummary.Content.symbol(systemImage: "hand.thumbsup", title: Text(verbatim: "Love"))
        let picker = ReactionPicker([.emoji("👍"), like, .emoji("😂"), .emoji("👍"), love], selection: .constant(nil)) {}
        let applied = AppliedAccessibilityReading.values(in: picker)
        let thumbs = ReactionPickerLook.accessibility(of: .emoji("👍"), isChosen: false)
        #expect(applied.filter { $0 == thumbs }.count == 1)
        #expect(applied.contains(ReactionPickerLook.accessibility(of: like, isChosen: false)))
        let loveShown = applied.contains(ReactionPickerLook.accessibility(of: love, isChosen: false))
        #expect(!loveShown, "one symbol, one reaction")
        #expect(applied.contains(ReactionPickerLook.accessibility(of: .emoji("😂"), isChosen: false)))
    }

    @Test("With keyboard focus a reaction draws the theme's focus ring; without it, none")
    func focusRing() throws {
        func ringPixels(isFocused: Bool) throws -> Int {
            let view = ReactionStrip([ReactionSummary(.emoji("👍"), count: 1)], onTap: { _ in })
                .forcingAccessibility(isFocused ? .keyboardFocus : [])
                .padding(4)
                .theme(.solid)
                .environment(\.colorScheme, .light)
            let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
            let ring = FocusRingLook.color(in: Theme.solid.palette(for: .light), borders: Theme.solid.borders)
            return pixels.count(of: ring, inColumns: 0..<pixels.width)
        }
        #expect(try ringPixels(isFocused: true) > 0)
        #expect(try ringPixels(isFocused: false) == 0)
    }

    @Test(
        "The strip lines up from the leading edge: the left, or the right right to left, in every theme",
        arguments: Theme.Family.allCases
    )
    func stripMirrors(family: Theme.Family) throws {
        // The person's own reaction is drawn on the accent's quiet surface.
        let accent = family.theme.palette(for: .light).accent.surface
        for direction in [LayoutDirection.leftToRight, .rightToLeft] {
            // A count chip in the person's own tone, alone in a wide frame: it sits at the leading edge.
            let view = ReactionStrip(
                [ReactionSummary(.symbol(systemImage: "heart.fill", title: Text(verbatim: "Love")), count: 3,
                                 includesYou: true)],
                onTap: { _ in }
            )
            .frame(width: 300, alignment: .leading)
            .theme(family.theme)
            .environment(\.colorScheme, .light)
            .environment(\.layoutDirection, direction)
            .environment(\._accessibilityReduceTransparency, true)
            let pixels = try #require(OffscreenDrawing.image(of: view).flatMap(Pixels.init))
            let third = pixels.width / 3
            let left = pixels.count(of: accent, inColumns: 0..<third)
            let right = pixels.count(of: accent, inColumns: (pixels.width - third)..<pixels.width)
            if direction == .leftToRight {
                #expect(left > 0 && right == 0, "\(family)")
            } else {
                #expect(right > 0 && left == 0, "\(family)")
            }
        }
    }

    @Test("Their tokens change the theme's for them alone")
    func tokens() {
        #expect(ReactionStripTokens().resolvedMaximumShown == 3)
        #expect(ReactionStripTokens(maximumShown: 0).resolvedMaximumShown == 1)
        #expect(ReactionStripTokens().resolvedYoursTone == .accent)
        #expect(ReactionPickerTokens().resolvedEmojiTextStyle == .title2)
        let components = Theme.Components(
            reactionStrip: ReactionStripTokens(yoursTone: .success),
            reactionPicker: ReactionPickerTokens(spacing: 2)
        )
        #expect(components.overriddenNames == ["reactionStrip", "reactionPicker"])
    }
}
