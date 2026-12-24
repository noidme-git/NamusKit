import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the entry samples writes, as ``duty(of:)`` asks.
    static func entryDuty(of sample: EntrySample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .searchField, .searchFieldWithText, .searchFieldSubmitting:
            .writes(.searchField)
        case .searchFieldAccessories, .searchFieldAccessoryUnavailable, .searchFieldButton, .searchFieldPrompts:
            .writes(.searchField)
        case .searchSuggestionRow, .searchSuggestionRowRecent, .searchSuggestionRowCategory:
            .writes(.searchSuggestionRow)
        case .searchSuggestionRowScope, .searchSuggestionRowPhoto:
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
        case .completionList:
            .writes(.completionList)
        case .voiceSearchOverlay:
            .writes(.voiceSearchOverlay)
        }
    }

    /// Draws a ``completionList(isPresented:items:edge:onChoose:row:)`` with two rows, which writes how many show, then
    /// chooses one by a tap and one by Return through the seams its rows and its keys call, and returns what it writes.
    static func driveCompletionList(_ log: Log) -> [Written] {
        let names = [appText, appText + " 2"].map(DrivenName.init)
        _ = Stage(
            Text(verbatim: appText)
                .completionList(isPresented: .constant(true), items: names) { _ in } row: { name in
                    Text(verbatim: name.id)
                }
                .frame(width: 340, height: 200, alignment: .top)
                .log(log)
        )
        let events = CompletionListEvents(log: log)
        let isPresented = HeldValue(true)
        CompletionListLook.choose(
            names[0],
            at: 0,
            source: .tap,
            isPresented: isPresented.binding,
            events: events
        ) { _ in }
        _ = CompletionListLook.returnPressed(
            highlighted: 1,
            items: names,
            isPresented: isPresented.binding,
            events: events
        ) { _ in }
        return [
            Written(.debug, "shown count=2"),
            Written(.info, "chosen index=0 source=tap"),
            Written(.info, "chosen index=1 source=keyboard")
        ]
    }

    /// A row a driven completion list shows, named by the app's words.
    private struct DrivenName: Identifiable {
        let id: String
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

    /// Draws a ``VoiceSearchOverlay`` hearing the app's text, which writes its phase, then shows it denied and taps
    /// Stop, Close, Try Again and a language, through the seams its views call, and returns what it writes.
    static func driveVoiceSearchOverlay(_ log: Log) -> [Written] {
        let languages = [MenuAction(id: appText, Text(verbatim: appText)) {}]
        _ = Stage(
            VoiceSearchOverlay(
                phase: .hearing(transcript: Text(verbatim: appText)),
                levels: [0.5],
                language: Text(verbatim: appText),
                languages: languages,
                stopTitle: Text(verbatim: appText),
                onStop: {},
                onCancel: {},
                onRetry: {},
                denied: { Text(verbatim: appText) }
            )
            .frame(width: 360, height: 480)
            .log(log)
        )
        let events = VoiceSearchOverlayEvents(log: log)
        VoiceSearchOverlayLook.shown(.denied, events: events)
        VoiceSearchOverlayLook.stop(events: events) {}
        VoiceSearchOverlayLook.cancel(events: events) {}
        VoiceSearchOverlayLook.retry(events: events) {}
        VoiceSearchOverlayLook.chooseLanguage(languages[0].id, in: languages, events: events)
        return [
            Written(.debug, "phase name=hearing"),
            Written(.debug, "phase name=denied"),
            Written(.warning, "denied"),
            Written(.info, "stopped"),
            Written(.info, "cancelled"),
            Written(.info, "retried"),
            Written(.info, "languageChosen index=0")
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
        SearchFieldLook.tapAccessory(at: 1, events: events) {}
        SearchFieldLook.open(events: events) {}
        return [
            Written(.debug, "focusChanged isFocused=true"),
            Written(.info, "submitted length=\(appText.count)"),
            Written(.debug, "submitting isSubmitting=true"),
            Written(.debug, "submitting isSubmitting=false"),
            Written(.info, "cleared"),
            Written(.info, "accessoryTapped index=1"),
            Written(.info, "opened")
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
            Written(.info, "recentDeleted index=2 source=gesture"),
            Written(.info, "recentDeleted index=3 source=accessibilityAction")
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
