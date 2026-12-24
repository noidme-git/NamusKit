import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct RequestActionBarTests {
    static let english = Locale(identifier: "en_IN")
    static let all = Set(RequestAction.allCases)
    private typealias Look = RequestActionBarLook
    private typealias Buttons = RequestActionBarLook.Buttons
    private typealias Written = LogCoverageTests.Written

    @Test("Each status offers the actions that apply to it, the main one as the primary button")
    func buttonsByStatus() {
        #expect(Look.buttons(status: .notSent, offered: Self.all, working: nil) == Buttons(primary: .send))
        #expect(Look.buttons(status: .received, offered: Self.all, working: nil) == Buttons(
            primary: .accept,
            secondary: .decline
        ))
        #expect(Look.buttons(status: .sent, offered: Self.all, working: nil) == Buttons(
            primary: .remind,
            secondary: .cancel
        ))
        #expect(Look.buttons(status: .expired, offered: Self.all, working: nil) == Buttons(primary: .send))
        #expect(Look.buttons(status: .accepted, offered: Self.all, working: nil) == Buttons())
        #expect(Look.buttons(status: .declined, offered: Self.all, working: nil) == Buttons())
    }

    @Test("Only the actions the app supports show; one left on its own is the primary")
    func buttonsOffered() {
        #expect(Look.buttons(status: .received, offered: [.decline], working: nil) == Buttons(primary: .decline))
        #expect(Look.buttons(status: .sent, offered: [.send, .cancel], working: nil) == Buttons(primary: .cancel))
        #expect(Look.buttons(status: .notSent, offered: [.accept, .decline], working: nil) == Buttons())
    }

    @Test("While the app works on an action, only that action shows, as the primary, which waits")
    func buttonsWorking() {
        #expect(Look.buttons(status: .received, offered: Self.all, working: .decline) == Buttons(primary: .decline))
        #expect(Look.buttons(status: .notSent, offered: Self.all, working: .send) == Buttons(primary: .send))
    }

    @Test("Each action is named for what it does, neutrally; sending takes the app's words where it gives them")
    func titles() {
        #expect(RequestAction.allCases.map { String(localized: $0.title) } == [
            "Send Request", "Accept", "Decline", "Withdraw", "Remind"
        ])
        let interest = Text(verbatim: "Send interest")
        #expect(Look.title(of: .send, sendTitle: interest) == interest)
        #expect(Look.title(of: .send, sendTitle: nil) == Text(RequestAction.send.title))
        #expect(Look.title(of: .accept, sendTitle: interest) == Text(RequestAction.accept.title))
    }

    @Test("Where the request stands is said in words, except while there's none or it waits on the person")
    func statusWords() {
        #expect(RequestStatus.allCases.map { $0.words.map { String(localized: $0) } } == [
            nil, "Request sent", nil, "Accepted", "Declined", "Expired"
        ])
    }

    @Test("The time left shows only while the request waits for an answer")
    func timeLeft() {
        #expect(RequestStatus.allCases.filter(Look.showsTimeLeft) == [.sent, .received])
    }

    @Test("Its summary shows where there's something to say: words, time left, a failure or the save toggle")
    func summaryShown() {
        let soon = Date(timeIntervalSince1970: 1_000)
        #expect(!Look.hasSummary(status: .notSent, expiresAt: nil, savesProfile: false, hasFailed: false))
        #expect(!Look.hasSummary(status: .received, expiresAt: nil, savesProfile: false, hasFailed: false))
        #expect(!Look.hasSummary(status: .notSent, expiresAt: soon, savesProfile: false, hasFailed: false))
        #expect(Look.hasSummary(status: .received, expiresAt: soon, savesProfile: false, hasFailed: false))
        #expect(Look.hasSummary(status: .sent, expiresAt: nil, savesProfile: false, hasFailed: false))
        #expect(Look.hasSummary(status: .notSent, expiresAt: nil, savesProfile: true, hasFailed: false))
        #expect(Look.hasSummary(status: .notSent, expiresAt: nil, savesProfile: false, hasFailed: true))
    }

    @Test("A tap writes the action at info by its name; declining asks first, the others run")
    func taps() {
        let log = ComponentLog()
        let events = RequestActionBarEvents(log: log.log)
        #expect(Look.tap(.decline, events: events) == .confirm)
        #expect(Look.tap(.accept, events: events) == .run)
        #expect(Look.tap(.send, events: events) == .run)
        events.declineConfirmed()
        events.declineCancelled()
        #expect(log.written == [
            Written(.info, "tapped action=decline"),
            Written(.info, "tapped action=accept"),
            Written(.info, "tapped action=send"),
            Written(.info, "declineConfirmed"),
            Written(.info, "declineCancelled")
        ])
    }

    @Test("An action runs the app's once; one that fails is written at error by its name and the error's kind")
    func runs() async {
        let log = ComponentLog()
        let events = RequestActionBarEvents(log: log.log)
        var performed: [RequestAction] = []
        let went = await Look.run(.accept, events: events) { performed.append($0) }
        #expect(went == .went)
        #expect(performed == [.accept])
        #expect(log.written.isEmpty, "the tap was written as it was tapped")
        let failed = await Look.run(.cancel, events: events) { _ in throw FakeRequestFailure.offline }
        #expect(failed == .failed)
        #expect(log.written == [Written(.error, "failed action=cancel error=FakeRequestFailure.offline")])
    }

    @Test("Where the request stands is written at debug, and each change is announced in its words where it has them")
    func statusChanges() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        let events = RequestActionBarEvents(log: log.log)
        events.status(.notSent)
        Look.statusChanged(.sent, events: events, locale: Self.english, announcer: announcer)
        Look.statusChanged(.received, events: events, locale: Self.english, announcer: announcer)
        Look.statusChanged(.declined, events: events, locale: Self.english, announcer: announcer)
        #expect(heard.words == ["Request sent", "Declined"])
        #expect(log.written == [
            Written(.debug, "status status=notSent"),
            Written(.debug, "status status=sent"),
            Written(.debug, "status status=received"),
            Written(.debug, "status status=declined")
        ])
    }

    /// Withdrawing leaves the request with no words to say, and a reminder leaves it as it was, so neither was ever
    /// announced: a VoiceOver user heard nothing once either went through.
    @Test("A request withdrawn or a reminder sent is announced, since where the request stands then says neither")
    func doneAnnounced() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        for action in RequestAction.allCases {
            Look.announceDone(action, locale: Self.english, announcer: announcer)
        }
        #expect(heard.words == ["Request withdrawn", "Reminder sent"], "the others' new standing says it")
    }

    /// The bookmark's words and symbol were the kit's alone, so an app whose list is a shortlist, a star, couldn't
    /// say so to VoiceOver or Voice Control.
    @Test("The save toggle is called in the app's words where it gives them, else the bar's Save")
    func saveLabel() {
        let shortlist = Text(verbatim: "Shortlist")
        #expect(Look.saveLabel(shortlist) == shortlist)
        #expect(Look.saveLabel(nil) == Text(Look.saveWords))
    }

    @Test("A failed action is said above the buttons and announced; declining is asked as a question")
    func failureAndQuestion() {
        let heard = HeardAnnouncements()
        FailureAnnouncement.announce(in: Self.english, through: Announcer { heard.announce($0) })
        #expect(heard.words == ["Couldn't do that. Try again."])
        #expect(String(localized: KitWords.couldNotDoThat) == "Couldn't do that. Try again.")
        #expect(String(localized: RequestAction.declineQuestion) == "Decline this request?")
    }

    @Test("VoiceOver reads the summary's parts first, each its own element, so the save toggle stays a toggle")
    func summaryAccessibility() {
        #expect(Look.summaryAccessibility.element == .container)
        #expect(Look.summaryAccessibility.sortPriority > 0)
        let bar = RequestActionBar(status: .sent, isSaved: .constant(false)) { _ in }
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 360))
        #expect(applied.contains(Look.summaryAccessibility))
        #expect(!applied.contains(ActionBarLook.summaryAccessibility), "never one element over the toggle")
        #expect(applied.contains(ActionBarLook.accessibility), "an action bar's group, with its buttons")
    }

    @Test("Accepted or declined, it shows where the request stands on the bar's surface, with no buttons")
    func noButtons() {
        let bar = RequestActionBar(status: .accepted) { _ in }
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 360))
        #expect(applied.contains(Look.summaryAccessibility))
        #expect(!applied.contains(ActionBarLook.accessibility))
    }

    @Test(
        "It draws in each direction, in every theme, with and without its summary",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let ends = Date(timeIntervalSinceNow: 86_400)
        // Room around it for an elevated theme's shadow.
        try ComponentDirection.expectDraws(
            RequestActionBar(status: .received, expiresAt: ends, isSaved: .constant(true)) { _ in }.padding(20),
            width: 400,
            height: 200,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            RequestActionBar(status: .notSent) { _ in }.padding(20),
            width: 400,
            height: 160,
            family: family,
            direction: direction
        )
    }

    @Test(
        "The app's words for sending and the bar's parts in each script show whole on a narrow phone, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            RequestActionBar(status: .notSent, sendTitle: title) { _ in }
        }
        try ComponentScripts.expectInside(
            RequestActionBar(
                status: .received,
                expiresAt: Date(timeIntervalSinceNow: 86_400),
                isSaved: .constant(false)
            ) { _ in },
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("The space between its summary's parts comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(RequestActionBarMetrics(RequestActionBarTokens(), in: theme).spacing == theme.spacing.xSmall)
        let custom = RequestActionBarMetrics(RequestActionBarTokens(spacing: 20), in: theme)
        #expect(custom.spacing == TokenSafety.length((20 * theme.density.scale).rounded()))
    }

    /// The bookmark said the kit's "Save", which main gave to keeping a message's edit, so no language could say the
    /// two apart.
    @Test("The bookmark's Save is the bar's own word, keyed apart from the message editor's")
    func saveIsTheBars() {
        #expect(RequestActionBarLook.saveWords.key == "request-action-bar.save")
        #expect(String(localized: RequestActionBarLook.saveWords) == "Save")
        #expect(RequestActionBarLook.saveWords.key != KitWords.save.key)
    }
}

/// A failure the app's request action throws, as a network call does: declared at the top level, so the log names it
/// by its type and case alone.
enum FakeRequestFailure: Error {
    case offline
}
