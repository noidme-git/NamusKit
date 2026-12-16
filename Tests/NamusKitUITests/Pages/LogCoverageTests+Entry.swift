import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the entry samples writes, as ``duty(of:)`` asks.
    static func entryDuty(of sample: EntrySample) -> Duty {
        switch sample {
        case .searchField, .searchFieldWithText, .searchFieldSubmitting:
            .writes(.searchField)
        case .searchSuggestionRow, .searchSuggestionRowRecent, .searchSuggestionRowCategory:
            .writes(.searchSuggestionRow)
        case .codeField, .codeFieldTyped, .codeFieldInvalid, .codeFieldAlphanumeric:
            .writes(.codeField)
        case .copyableText, .copyableTextLabelled:
            .writes(.copyableText)
        case .couponField, .couponFieldApplied, .couponFieldRejected:
            .writes(.couponField)
        case .numberPad, .numberPadLocked:
            .writes(.numberPad)
        case .findBar, .findBarNoResults:
            .writes(.findBar)
        }
    }

    /// Draws a ``FindBar`` with many matches, which writes their band, then steps back, and on by the button and by
    /// Return, through the seams its buttons and its field call, and returns what it writes.
    static func driveFindBar(_ log: Log) -> [Written] {
        _ = Stage(FindBar(text: .constant(appText), current: 1, total: 12) {} onNext: {}.frame(width: 360).log(log))
        let events = FindBarEvents(log: log)
        let position = FindBarLook.Position(current: 1, total: 12, hasWords: true)
        FindBarLook.previous(position, events: events) {}
        FindBarLook.next(position, source: .button, events: events) {}
        FindBarLook.next(position, source: .returnKey, events: events) {}
        return [
            Written(.debug, "matches band=many"),
            Written(.info, "previousTapped"),
            Written(.info, "nextTapped source=button"),
            Written(.info, "nextTapped source=return")
        ]
    }

    static func driveSearchField(_ log: Log) -> [Written] {
        // Drawing it writes nothing; focus, a submit and the clear button go through the seams its views call.
        _ = Stage(SearchField(appText, text: .constant(appText)).log(log))
        let events = SearchFieldEvents(log: log)
        events.focusChanged(isFocused: true)
        SearchFieldLook.submit(appText, events: events) {}
        for isSubmitting in [true, false] {
            SearchFieldLook.submittingChanged(
                isSubmitting,
                events: events,
                locale: Locale(identifier: "en"),
                announcer: Announcer { _ in }
            )
        }
        let words = TypedWords(text: appText)
        SearchFieldLook.clear(Binding(get: { words.text }, set: { words.text = $0 }), events: events)
        return [
            Written(.debug, "focusChanged isFocused=true"),
            Written(.info, "submitted length=\(appText.count)"),
            Written(.debug, "submitting isSubmitting=true"),
            Written(.debug, "submitting isSubmitting=false"),
            Written(.info, "cleared")
        ]
    }

    static func driveSearchSuggestionRow(_ log: Log) -> [Written] {
        _ = Stage(SearchSuggestionRow(appText, kind: .recent, index: 2, onDelete: {}, onChoose: {}).log(log))
        let events = SearchSuggestionRowEvents(log: log)
        SearchSuggestionRowLook.choose(kind: .recent, index: 2, events: events) {}
        SearchSuggestionRowLook.fill(index: 2, events: events) {}
        SearchSuggestionRowLook.delete(index: 2, source: .gesture, events: events) {}
        SearchSuggestionRowLook.delete(index: 3, source: .accessibilityAction, events: events) {}
        return [
            Written(.info, "chosen kind=recent index=2"),
            Written(.info, "filled index=2"),
            Written(.info, "recentDeleted index=2 source=swipe"),
            Written(.info, "recentDeleted index=3 source=action")
        ]
    }

    static func driveCodeField(_ log: Log) -> [Written] {
        func field(_ code: String, isInvalid: Bool) -> some View {
            CodeField(code: .constant(code), isInvalid: isInvalid, label: Text(verbatim: appText))
                .environment(\.announcer, Announcer { _ in })
                .log(log)
        }
        let stage = Stage(field("", isInvalid: false))
        stage.show(field("4", isInvalid: false))
        stage.show(field("482193", isInvalid: false))
        stage.show(field("482193", isInvalid: true))
        return [
            Written(.debug, "filled count=1 length=6"),
            Written(.debug, "filled count=6 length=6"),
            Written(.info, "pasted"),
            Written(.info, "completed"),
            Written(.warning, "invalid")
        ]
    }

    static func driveCopyableText(_ log: Log) -> [Written] {
        _ = Stage(CopyableText(appText, label: Text(verbatim: appText)).log(log))
        CopyableTextLook.copy(
            appText,
            to: Pasteboard { _ in },
            events: CopyableTextEvents(log: log),
            announcer: Announcer { _ in },
            locale: Locale(identifier: "en")
        )
        return [Written(.info, "copied")]
    }
}
