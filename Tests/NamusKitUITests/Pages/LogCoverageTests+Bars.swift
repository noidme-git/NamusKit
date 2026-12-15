import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``QuoteBar`` for an edit, then closes it through the seam its button calls, and returns what it writes.
    static func driveQuoteBar(_ log: Log) -> [Written] {
        let quote = QuoteSummary(
            author: Text(verbatim: appText),
            colorSeed: appText,
            content: .available(kind: .text, excerpt: Text(verbatim: appText))
        )
        _ = Stage(QuoteBar(quote, kind: .edit) {}.log(log))
        QuoteBarLook.close(.edit, events: QuoteBarEvents(log: log)) {}
        return [Written(.info, "closed kind=edit")]
    }

    /// Shows an ``OngoingBar`` with a running time, takes the time and adds a stop button, taps it and its stop
    /// through the seams its buttons call, then hides it, and returns what it writes.
    static func driveOngoingBar(_ log: Log) -> [Written] {
        let stop = BarAction(appText) {}
        func bar(since: Date?, stop: BarAction?, isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                OngoingBar(appText, systemImage: appText, since: since, stop: stop) {}
            }
            .log(log)
        }
        let stage = Stage(bar(since: .distantPast, stop: nil, isShown: true))
        stage.show(bar(since: nil, stop: stop, isShown: true))
        let events = OngoingBarEvents(log: log)
        OngoingBarLook.returnTo(events: events) {}
        OngoingBarLook.stop(stop, events: events)
        stage.show(bar(since: nil, stop: stop, isShown: false))
        return [
            Written(.notice, "appeared running=true stop=false"),
            Written(.notice, "changed running=false stop=true"),
            Written(.info, "returnTapped"),
            Written(.info, "stopTapped"),
            Written(.notice, "disappeared")
        ]
    }

    /// Draws a ``PersonTitle`` that opens a profile, taps it through the seam its button calls, and returns what it
    /// writes.
    static func drivePersonTitle(_ log: Log) -> [Written] {
        _ = Stage(PersonTitle(appText, presence: .online) {}.log(log))
        PersonTitleLook.tap(events: PersonTitleEvents(log: log)) {}
        return [Written(.info, "tapped")]
    }

    /// Shows a ``RecordingBar`` held, then locked, taps its buttons through the seam they call, puts it on hold, and
    /// hides it, and returns what it writes.
    static func driveRecordingBar(_ log: Log) -> [Written] {
        func bar(_ phase: RecordingPhase, isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                RecordingBar(phase: phase, levels: [0.5], onDelete: {}, onPause: {}, onResume: {}, onSend: {})
            }
            .log(log)
        }
        let start = Date(timeIntervalSince1970: 1_796_000_000)
        let stage = Stage(bar(.held(since: start), isShown: true))
        stage.show(bar(.locked(since: start), isShown: true))
        let actions = RecordingBarActions(onDelete: {}, onPause: {}, onResume: {}, onSend: {})
        let events = RecordingBarEvents(log: log)
        let locked = RecordingPhase.locked(since: start)
        for button in RecordingBarButton.allCases {
            RecordingBarLook.tap(button, phase: locked, now: start + 30, events: events, actions: actions)
        }
        stage.show(bar(.paused(length: .seconds(30)), isShown: true))
        stage.show(bar(.paused(length: .seconds(30)), isShown: false))
        return [
            Written(.debug, "appeared phase=held"),
            Written(.debug, "changed phase=locked"),
            Written(.info, "deleteTapped"),
            Written(.info, "pauseTapped"),
            Written(.info, "resumeTapped"),
            Written(.info, "sendTapped length=underOneMinute"),
            Written(.debug, "changed phase=paused"),
            Written(.debug, "disappeared")
        ]
    }
}
