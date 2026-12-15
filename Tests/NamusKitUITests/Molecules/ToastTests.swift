import NamusKitCore
import NamusKitTesting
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
        let wait = Task { await ToastLook.expires(after: .seconds(4), stopwatch: Stopwatch(ManualClock())) }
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

    @Test("Its words, and a toast that's one button, offer \"Dismiss\" among their actions, in place of the swipe")
    func spokenWords() {
        #expect(ToastLook.wordsAccessibility.actions.map { $0.name.english } == ["Dismiss"])
        #expect(ToastLook.wordsAccessibility.element == .combined)
        #expect(ToastLook.wholeAccessibility.actions.map { $0.name.english } == ["Dismiss"])
        #expect(ToastLook.wholeAccessibility.element == .combined)
        #expect(ToastLook.accessibility.element == .container)
    }

    /// The coverage read a toast with a button only by its words, so nothing proved its button was a kit control.
    @Test("A toast's button, beside its words or the whole toast, takes the focus ring and taps over the minimum area")
    func controls() {
        let beside = AppliedAccessibilityReading.values(in: Toast(String("Removed"), actionTitle: String("Undo")) {})
        #expect(beside.contains(ToastLook.wordsAccessibility), "its words, with Dismiss")
        #expect(beside.contains(ButtonChromeLook.labelAccessibility), "its button")
        let whole = AppliedAccessibilityReading.values(in: Toast(String("Ada sent a photo")) {})
        #expect(whole.contains(ToastLook.wholeAccessibility))
        #expect(whole.contains(ButtonChromeLook.labelAccessibility), "the toast that's one button")
    }

    @Test("The action writes at info, takes the toast away for its action, then runs")
    func action() {
        let log = ComponentLog()
        let reasons = DismissalReasons()
        ToastLook.act(events: ToastEvents(log: log.log), dismissal: ToastDismissal { reasons.all.append($0) }) {
            reasons.ranAction.append(reasons.all.count)
        }
        #expect(reasons.all == [.action])
        #expect(reasons.ranAction == [1], "the toast was asked to go before the action ran")
        #expect(log.written == [LogCoverageTests.Written(.info, "actionTapped")])
    }

    @Test("An action that shows another toast, as Undo shows Restored, keeps it: one goes for its action, one shows")
    func actionShowsAnother() {
        let log = ComponentLog()
        let presentation = ToastShown()
        let caught = DismissalCatch()
        func screen() -> some View {
            Color.clear
                .toast(item: Binding(get: { presentation.item }, set: { presentation.item = $0 })) { _ in
                    Toast(String("Removed"), actionTitle: String("Undo"), action: {}, leading: {
                        DismissalProbe(caught: caught)
                    })
                }
                .environment(\.announcer, Announcer { _ in })
                .environment(\.viewClock, ViewClock(ManualClock()))
                .log(log.log)
        }
        presentation.item = ToastShown.Item(id: 1)
        let stage = Stage(screen())
        ToastLook.act(events: ToastEvents(log: log.log), dismissal: caught.dismissal) {
            presentation.item = ToastShown.Item(id: 2)
        }
        stage.show(screen())
        #expect(presentation.item?.id == 2, "the toast the action showed stays")
        #expect(log.written.filter { $0.level != .debug } == [
            LogCoverageTests.Written(.notice, "shown edge=bottom action=true"),
            LogCoverageTests.Written(.info, "actionTapped"),
            LogCoverageTests.Written(.notice, "dismissed reason=action"),
            LogCoverageTests.Written(.notice, "shown edge=bottom action=true")
        ])
    }

    @Test("Shown, a toast stays its time on the view's clock, twice as long with VoiceOver, then goes for timing out")
    func timesOut() async {
        let log = ComponentLog()
        let presentation = ToastShown()
        let caught = DismissalCatch()
        func screen() -> some View {
            Color.clear
                .toast(item: Binding(get: { presentation.item }, set: { presentation.item = $0 })) { _ in
                    Toast(String("Saved"), leading: { DismissalProbe(caught: caught) })
                }
                .environment(\.announcer, Announcer { _ in })
                .environment(\.viewClock, ViewClock(ManualClock()))
                .log(log.log)
        }
        presentation.item = ToastShown.Item(id: 1)
        let stage = Stage(screen())
        guard let dismissal = caught.dismissal else {
            Issue.record("the toast was given no dismissal")
            return
        }
        let clock = ManualClock()
        let wait = Task {
            await ToastLook.timeOut(
                after: ToastLook.duration(.seconds(4), isVoiceOverRunning: true),
                stopwatch: Stopwatch(clock),
                dismissal: dismissal
            )
        }
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(8)), "VoiceOver doubles the wait")
        clock.advance(by: .seconds(8))
        await wait.value
        stage.show(screen())
        #expect(presentation.item == nil)
        #expect(log.written.last == LogCoverageTests.Written(.notice, "dismissed reason=timeout"))
    }

    @Test("A wait that ends after its toast was replaced takes nothing away: the new toast's wait starts over")
    func replacedWaitDismissesNothing() async {
        let clock = ManualClock()
        let reasons = DismissalReasons()
        let wait = Task {
            await ToastLook.timeOut(
                after: .seconds(4),
                stopwatch: Stopwatch(clock),
                dismissal: ToastDismissal { reasons.all.append($0) }
            )
        }
        await clock.waitForSleepers(count: 1)
        wait.cancel()
        await wait.value
        clock.advance(by: .seconds(4))
        #expect(reasons.all.isEmpty)
    }

    @Test("Shown, a toast announces its title and writes how; replaced and taken away, it writes why it went")
    func announcesAndLogs() {
        let log = ComponentLog()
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
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func leadingView(family: Theme.Family, direction: LayoutDirection) throws {
        let toast = Toast(ComponentDirection.probe(ComponentDirection.red), action: {}, leading: {
            ComponentDirection.probe(ComponentDirection.blue)
        })
        .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.blue,
            before: ComponentDirection.red,
            in: toast,
            family: family,
            direction: direction
        )
    }

    /// At accessibility text sizes the action stayed beside the words, which then wrapped a word or two to a line.
    @Test(
        "Its action sits after its words, and under them at accessibility text sizes, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func actionReflows(family: Theme.Family, direction: LayoutDirection) throws {
        func placement(at textSize: DynamicTypeSize) throws -> PartPlacement {
            let toast = Toast(
                ComponentDirection.probe(ComponentDirection.red),
                actionTitle: ComponentDirection.probe(ComponentDirection.blue)
            ) {}
            .frame(width: 300)
            .environment(\.dynamicTypeSize, textSize)
            return try PartPlacement.of(
                ComponentDirection.blue,
                against: ComponentDirection.red,
                in: try ComponentDirection.draw(toast, in: family, direction: direction),
                direction: direction,
                tolerance: PartPlacement.textTolerance
            )
        }
        let beside = try placement(at: .large)
        #expect(beside == .after, "\(family), \(direction): \(beside)")
        let stacked = try placement(at: .accessibility1)
        #expect(stacked == .below(.leading), "\(family), \(direction): \(stacked)")
    }

    @Test(
        "A title in Hindi, Tamil and Telugu shows whole beside its action, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            Toast(title, actionTitle: Text(verbatim: "Undo")) {}
        }
    }
}

/// The reasons a test's toast was asked to go, first first.
@MainActor
final class DismissalReasons {
    var all: [ToastDismissal.Reason] = []
    /// How many reasons had been given each time the toast's action ran.
    var ranAction: [Int] = []
}

/// The dismissal a test's toast was given, as its own action, swipe and named action reach it.
@MainActor
final class DismissalCatch {
    var dismissal: ToastDismissal?
}

/// Drawn inside a toast, it keeps the dismissal the toast was given in `caught`.
struct DismissalProbe: View {
    let caught: DismissalCatch

    @Environment(\.toastDismissal) private var dismissal

    var body: some View {
        Color.clear
            .frame(width: 1, height: 1)
            .onAppear { caught.dismissal = dismissal }
    }
}
