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

    @Test("A change of state is announced as Locked, Requested or Unlocked")
    func announced() {
        let heard = HeardAnnouncements()
        for state in [GateState.requested, .unlocked, .locked] {
            GatedContentLook.stateChanged(to: state, locale: Self.english, announce: heard.announce)
        }
        #expect(heard.words == ["Requested", "Unlocked", "Locked"])
    }

    @Test("A tap on the way forward is written at info with the reason, never the message, then runs the action")
    func tap() {
        let log = MoleculeLog()
        var tapped = 0
        GatedContentLook.tap({ tapped += 1 }, reason: .plan, events: GatedContentEvents(log: log.log))
        #expect(tapped == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "actionTapped reason=plan")])
    }

    @Test("It's written at notice as it shows, as its state changes and as it goes, with its state and reason")
    func showing() {
        let log = MoleculeLog()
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

    @Test("VoiceOver reads the message in place of the hidden content, then the button, which takes taps with its ring")
    func words() {
        let message = Text(verbatim: "Contact details show once she accepts")
        let locked = GatedContent(
            state: .locked,
            reason: .acceptance,
            message: message,
            actionTitle: Text(verbatim: "Send request"),
            action: {},
            content: { Text(verbatim: "+91 98765 43210") }
        )
        let applied = AppliedAccessibilityReading.values(in: locked.frame(width: 340))
        #expect(applied.contains(GatedContentLook.accessibility))
        #expect(applied.contains(ConcealedLook.coverAccessibility(label: message)))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        let said = applied.map(AccessibilityWords.init).flatMap { [$0.label, $0.value, $0.hint] }.compactMap(\.self)
        #expect(!said.contains { $0.contains("98765") }, "never the hidden content")
    }

    @Test(
        "Its content and button draw inside it in both directions, in every theme and state",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        for state in GateState.allCases {
            let gated = GatedContent(
                state: state,
                reason: .acceptance,
                message: Text(verbatim: "Shown once she accepts"),
                actionTitle: Text(verbatim: "Send request"),
                action: {},
                content: { MoleculeDirection.probe(MoleculeDirection.red) }
            )
            try MoleculeDirection.expectDraws(gated, width: 300, height: 160, family: family, direction: direction)
        }
    }

    @Test("Its tokens set the space inside its card and before its button, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = GatedContentTokens()
        #expect(standard.padding(in: theme)
            == Theme.ControlPadding(vertical: theme.spacing.medium, horizontal: theme.spacing.medium))
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        let custom = standard.overridden(by: GatedContentTokens(spacing: 20))
        #expect(custom.spacing(in: theme) == TokenSafety.length((20 * theme.density.scale).rounded()))
        #expect(Theme.Components().names(differingFrom: Theme.Components(gatedContent: custom)) == ["gatedContent"])
    }
}
