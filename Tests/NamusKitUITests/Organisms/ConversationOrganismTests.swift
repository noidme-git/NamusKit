import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation organisms: someone typing, and the way back to the newest message. Their tokens are checked with
/// the time line's and the notices' in ``ConversationMoleculeTests``.
@MainActor
struct ConversationOrganismTests {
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

    /// Someone typing posted its announcement to the system itself, past the environment's announcer, so no test heard
    /// it.
    @Test("Drawn, someone typing named by a string is announced once, through the environment's announcer")
    func typingAnnounces() {
        let heard = HeardAnnouncements()
        func indicator(_ label: String) -> some View {
            TypingIndicator(label)
                .environment(\.announcer, Announcer { heard.announce($0) })
        }
        let stage = Stage(indicator("Ada is typing"))
        stage.show(indicator("Ada is typing"))
        #expect(heard.words == ["Ada is typing"])
        _ = Stage(
            TypingIndicator(Text(verbatim: "Ada is typing"))
                .environment(\.announcer, Announcer { heard.announce($0) })
        )
        #expect(heard.words == ["Ada is typing"], "a Text keeps it quiet")
    }

    @Test("The jump button adds \"3 new\" to its name when there's a count, and nothing without one")
    func jumpWords() {
        #expect(JumpButtonLook.accessibility(newCount: 3).englishValue == "3 new")
        #expect(JumpButtonLook.accessibility(newCount: 0).value == nil)
        #expect(BuiltStrings.string(JumpButtonLook.name, in: Locale(identifier: "en_IN")) == "Scroll to Newest")
    }

    @Test("The jump button's name is the one Voice Control answers to, and it takes taps over the minimum area")
    func jumpTarget() {
        let applied = AppliedAccessibilityReading.values(in: JumpButton(newCount: 2) {})
        #expect(applied.contains { $0.inputLabels.first?.spokenEnglish == "Scroll to Newest" })
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains { $0.value?.english == "2 new" })
        // The count's badge is left out through the kit's seam: the button's value already says it.
        #expect(applied.contains(.hidden))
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
}
