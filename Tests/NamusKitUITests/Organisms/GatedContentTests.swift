import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct GatedContentTests {
    static let english = Locale(identifier: "en_IN")

    @Test("Locked shows the app's way forward where there is one, requested a dimmed Requested, unlocked nothing")
    func button() {
        #expect(GatedContentLook.button(state: .locked, hasAction: true) == .action)
        #expect(GatedContentLook.button(state: .locked, hasAction: false) == nil)
        #expect(GatedContentLook.button(state: .requested, hasAction: true) == .requested)
        #expect(GatedContentLook.button(state: .requested, hasAction: false) == .requested)
        #expect(GatedContentLook.button(state: .unlocked, hasAction: true) == nil)
        #expect(String(localized: GatedContentLook.requested) == "Requested")
    }

    @Test("A way forward passed on by a kit view is a button only where the app gave both its words and its action")
    func passedOnWayForward() {
        func hasButton(_ title: Text?, _ action: (() -> Void)?) -> Bool {
            let gated = GatedContent(
                state: .locked,
                reason: .plan,
                message: Text(verbatim: "Upgrade to see"),
                actionTitle: title,
                action: action
            ) {
                Text(verbatim: "12 people liked you")
            }
            return AppliedAccessibilityReading.values(in: gated.frame(width: 300))
                .contains(ButtonChromeLook.labelAccessibility)
        }
        #expect(hasButton(Text(verbatim: "See plans"), {}))
        #expect(!hasButton(Text(verbatim: "See plans"), nil), "words with nothing to do")
        #expect(!hasButton(nil, {}), "an action with no words")
        #expect(!hasButton(nil, nil))
    }

    @Test("A change of state is announced as Locked, Requested or Unlocked")
    func announced() {
        let heard = HeardAnnouncements()
        for state in [GateState.requested, .unlocked, .locked] {
            GatedContentLook.stateChanged(to: state, locale: Self.english, announcer: Announcer { heard.announce($0) })
        }
        #expect(heard.words == ["Requested", "Unlocked", "Locked"])
    }

    @Test("A tap on the way forward is written at info with the reason, never the message, then runs the action")
    func tap() {
        let log = ComponentLog()
        var tapped = 0
        GatedContentLook.tap({ tapped += 1 }, reason: .plan, events: GatedContentEvents(log: log.log))
        #expect(tapped == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "actionTapped reason=plan")])
    }

    @Test("It's written at notice as it shows, as its state changes and as it goes, with its state and reason")
    func showing() {
        let log = ComponentLog()
        func gated(_ state: GateState, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                GatedContent(state: state, reason: .request, message: Text(verbatim: "Photos show once she accepts")) {
                    Text(verbatim: "Hidden words")
                }
            }
            .log(log.log)
        }
        let stage = Stage(gated(.locked))
        stage.show(gated(.unlocked))
        stage.show(gated(.unlocked, isShown: false))
        let own = log.sink.entries
            .filter { $0.category == GatedContentEvents.category }
            .map(LogCoverageTests.Written.init)
        #expect(own == [
            LogCoverageTests.Written(.notice, "appeared state=locked reason=request"),
            LogCoverageTests.Written(.notice, "changed state=unlocked reason=request"),
            LogCoverageTests.Written(.notice, "disappeared")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Photos") && !$0.message.contains("Hidden") })
    }

    @Test(
        "VoiceOver reads the message once in place of the hidden content, then the button; unlocked, the content",
        arguments: GateState.allCases
    )
    func words(state: GateState) {
        let message = Text(verbatim: "Contact details show once she accepts")
        let gated = GatedContent(
            state: state,
            reason: .acceptance,
            message: message,
            actionTitle: Text(verbatim: "Send Request"),
            action: {},
            content: { Text(verbatim: "+91 98765 43210") }
        )
        let applied = AppliedAccessibilityReading.values(in: gated.frame(width: 340))
        let hidesContent = ConcealedLook.contentAccessibility(isConcealed: true)
        #expect(applied.contains(GatedContentLook.accessibility))
        if state == .unlocked {
            #expect(!applied.contains(hidesContent), "the content reads itself")
            #expect(!applied.contains(GatedContentLook.messageAccessibility(message)))
        } else {
            #expect(applied.contains(hidesContent), "the hidden content is out of VoiceOver's reach")
            #expect(applied.filter { $0 == GatedContentLook.messageAccessibility(message) }.count == 1)
            #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        }
    }

    @Test("Locked or asked for, a single line of content still shows the message and its lock under it")
    func messageDrawn() throws {
        func drawn(_ state: GateState) throws -> Pixels {
            try ComponentDirection.draw(
                GatedContent(
                    state: state,
                    reason: .acceptance,
                    message: ComponentDirection.probe(ComponentDirection.red),
                    content: { Text(verbatim: "+91 98765 43210") }
                )
                .frame(width: 300),
                in: .solid,
                direction: .leftToRight
            )
        }
        #expect(try drawn(.locked).centreColumn(of: ComponentDirection.red) != nil, "the message shows locked")
        #expect(try drawn(.requested).centreColumn(of: ComponentDirection.red) != nil, "and asked for")
        #expect(try drawn(.unlocked).centreColumn(of: ComponentDirection.red) == nil, "and goes once it's unlocked")
    }

    @Test(
        "Its content and button draw inside it in both directions, in every theme and state",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        for state in GateState.allCases {
            let gated = GatedContent(
                state: state,
                reason: .acceptance,
                message: Text(verbatim: "Shown once she accepts"),
                actionTitle: Text(verbatim: "Send Request"),
                action: {},
                content: { ComponentDirection.probe(ComponentDirection.red) }
            )
            try ComponentDirection.expectDraws(gated, width: 300, height: 160, family: family, direction: direction)
        }
    }

    @Test("Its tokens set the space inside its card and before its button, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = GatedContentTokens()
        #expect(standard.padding(in: theme)
            == Theme.ControlPadding(vertical: theme.spacing.medium, horizontal: theme.spacing.medium))
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        #expect(standard.resolvedMessageTextRole == .secondary)
        let custom = standard.overridden(by: GatedContentTokens(messageTextRole: .footnote, spacing: 20))
        #expect(custom.spacing(in: theme) == TokenSafety.length((20 * theme.density.scale).rounded()))
        #expect(custom.resolvedMessageTextRole == .footnote)
        #expect(Theme.Components().names(differingFrom: Theme.Components(gatedContent: custom)) == ["gatedContent"])
    }
}
