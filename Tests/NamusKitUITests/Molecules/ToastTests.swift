import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ToastTests {
    @Test("A toast stays for its time, twice as long while VoiceOver runs, and never less than none")
    func duration() {
        #expect(ToastLook.duration(.seconds(4), isVoiceOverRunning: false) == .seconds(4))
        #expect(ToastLook.duration(.seconds(4), isVoiceOverRunning: true) == .seconds(8))
        #expect(ToastLook.duration(.seconds(-1), isVoiceOverRunning: true) == .zero)
    }

    @Test("It expires once its time has passed on the clock it's given, waiting exactly that long")
    func expires() async {
        let clock = ImmediateClock()
        #expect(await ToastLook.expires(after: .seconds(4), stopwatch: Stopwatch(clock)))
        #expect(clock.sleeps == [.seconds(4)])
    }

    @Test("A wait cancelled first, as when the toast goes or another replaces it, doesn't expire it")
    func cancelledWait() async {
        let wait = Task { await ToastLook.expires(after: .seconds(4), stopwatch: Stopwatch(NeverClock())) }
        wait.cancel()
        #expect(await wait.value == false)
    }

    @Test("A toast follows a drag back towards its edge only, and goes once dragged past the minimum tap area")
    func swipe() {
        #expect(ToastLook.offset(following: 30, edge: .bottom) == 30)
        #expect(ToastLook.offset(following: -30, edge: .bottom) == 0)
        #expect(ToastLook.offset(following: -30, edge: .top) == -30)
        #expect(ToastLook.offset(following: 30, edge: .top) == 0)
        #expect(ToastLook.dismisses(HitArea.minimumSize, edge: .bottom))
        #expect(!ToastLook.dismisses(HitArea.minimumSize - 1, edge: .bottom))
        #expect(!ToastLook.dismisses(-200, edge: .bottom), "a drag away from the edge never dismisses")
    }

    @Test("A title the kit can read is spoken; one it can't, a key or a Text, has VoiceOver move to the toast")
    func cue() {
        #expect(Toast(String("Saved")).spokenTitle?.resolved(in: Locale(identifier: "en")) == "Saved")
        #expect(Toast(Text(verbatim: "Saved")).spokenTitle == nil)
        #expect(ToastLook.cue(spokenTitle: "Saved") == .speak("Saved"))
        #expect(ToastLook.cue(spokenTitle: nil) == .moveFocus)
    }

    @Test("Its words offer \"Dismiss\" among their actions; a toast that's one button reads as the system's button")
    func spokenWords() {
        #expect(ToastLook.wordsAccessibility.actions.map { $0.name.english } == ["Dismiss"])
        #expect(ToastLook.wordsAccessibility.element == .combined)
        #expect(ToastLook.wholeAccessibility.element == .combined)
        #expect(ToastLook.accessibility.element == .container)
    }

    @Test("The action writes at info, runs, and takes the toast away for its action")
    func action() {
        let log = MoleculeLog()
        let reasons = DismissalReasons()
        var ran = 0
        ToastLook.act(events: ToastEvents(log: log.log), dismissal: ToastDismissal { reasons.all.append($0) }) {
            ran += 1
        }
        #expect(ran == 1)
        #expect(reasons.all == [.action])
        #expect(log.written == [LogCoverageTests.Written(.info, "actionTapped")])
    }

    @Test("Shown, a toast announces its title and writes how; replaced and taken away, it writes why it went")
    func announcesAndLogs() {
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        let presentation = ToastShown()
        func screen() -> some View {
            Color.clear
                .toast(item: Binding(get: { presentation.item }, set: { presentation.item = $0 }), edge: .top) { _ in
                    Toast(String("Saved"))
                }
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .log(log.log)
        }
        presentation.item = ToastShown.Item(id: 1)
        let stage = Stage(screen())
        presentation.item = nil
        stage.show(screen())
        #expect(heard.words == ["Saved"])
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "shown edge=top action=false"),
            LogCoverageTests.Written(.debug, "announced spoken=true"),
            LogCoverageTests.Written(.notice, "dismissed reason=app")
        ])
    }

    @Test(
        "The leading view comes before the words, in every theme and both directions",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func leadingView(family: Theme.Family, direction: LayoutDirection) throws {
        let toast = Toast(MoleculeDirection.probe(MoleculeDirection.red), action: {}, leading: {
            MoleculeDirection.probe(MoleculeDirection.blue)
        })
        .frame(width: 300)
        try MoleculeDirection.expect(
            MoleculeDirection.blue,
            before: MoleculeDirection.red,
            in: toast,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A title in Hindi, Tamil and Telugu shows whole beside its action, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try MoleculeScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            Toast(title, actionTitle: Text(verbatim: "Undo")) {}
        }
    }
}

/// The reasons a test's toast was asked to go, first first.
@MainActor
final class DismissalReasons {
    var all: [ToastDismissal.Reason] = []
}
