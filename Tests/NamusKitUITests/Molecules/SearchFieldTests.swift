import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SearchFieldTests {
    @Test("The ring turns while the app searches, the clear button shows while there are words, and nothing otherwise")
    func trailing() {
        #expect(SearchFieldLook.trailing(text: "", isSubmitting: false) == SearchFieldLook.Trailing.none)
        #expect(SearchFieldLook.trailing(text: "Red shoes", isSubmitting: false) == .clear)
        #expect(SearchFieldLook.trailing(text: "Red shoes", isSubmitting: true) == .progress)
        #expect(SearchFieldLook.trailing(text: "", isSubmitting: true) == .progress)
    }

    @Test("VoiceOver hears a search field; the clear button is \"Clear text\", and Voice Control's \"Clear\" too")
    func spokenWords() {
        #expect(SearchFieldLook.fieldAccessibility.traits.contains(.isSearchField))
        #expect(SearchFieldLook.fieldAccessibility.label == .own, "the field reads its prompt and its words itself")
        let clear = IconButton(
            title: SearchFieldLook.clearName,
            otherNames: [SearchFieldLook.otherClearName],
            systemImage: SearchFieldLook.clearSymbol,
            style: .borderless,
            role: nil
        ) {}
        #expect(clear.accessibility.spokenGivenLabel == "Clear text")
        #expect(clear.accessibility.inputLabels.map(\.spokenEnglish) == ["Clear text", "Clear"])
    }

    @Test("Submitting writes how long the search is at info, never the words; clearing empties them and writes it")
    func submitAndClear() {
        let log = ComponentLog()
        let events = SearchFieldEvents(log: log.log)
        var submitted = 0
        SearchFieldLook.submit("Red shoes", events: events) { submitted += 1 }
        let words = TypedWords(text: "Red shoes")
        SearchFieldLook.clear(Binding(get: { words.text }, set: { words.text = $0 }), events: events)
        events.focusChanged(isFocused: false)
        #expect(submitted == 1)
        #expect(words.text.isEmpty)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "submitted length=9"),
            LogCoverageTests.Written(.info, "cleared"),
            LogCoverageTests.Written(.debug, "focusChanged isFocused=false")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Red") })
    }

    /// The ring took the clear button's place and VoiceOver heard nothing of it.
    @Test("Searching starts with \"In progress\" announced and written at debug; stopping is only written")
    func searchingIsAnnounced() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        func field(isSubmitting: Bool) -> some View {
            SearchField(String("Search"), text: .constant("Red shoes"), isSubmitting: isSubmitting)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        }
        let stage = Stage(field(isSubmitting: false))
        stage.show(field(isSubmitting: true))
        stage.show(field(isSubmitting: false))
        #expect(heard.words == ["In progress"])
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "submitting isSubmitting=true"),
            LogCoverageTests.Written(.debug, "submitting isSubmitting=false")
        ])
    }

    @Test("The field draws inside its frame in every theme and both directions, with words and while searching",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let field = VStack {
            SearchField(String("Search brands"), text: .constant(""))
            SearchField(String("Search brands"), text: .constant("Red shoes"), isSubmitting: true)
        }
        try ComponentDirection.expectDraws(field, width: 280, height: 120, family: family, direction: direction)
    }

    @Test("Words in Hindi, Tamil and Telugu stay inside the field at the largest size", arguments: ScriptSample.all)
    func scripts(sample: ScriptSample) throws {
        try ComponentScripts.expectInside(
            SearchField(sample.label, text: .constant(sample.title)),
            textSize: .accessibility5,
            width: ComponentScripts.narrowWidth
        )
    }
}

/// The words a test's field holds, as an app's state holds them.
@MainActor
final class TypedWords {
    var text: String

    init(text: String) {
        self.text = text
    }
}
