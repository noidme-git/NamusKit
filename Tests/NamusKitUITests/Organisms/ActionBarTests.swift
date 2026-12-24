import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ActionBarTests {
    static let english = Locale(identifier: "en_IN")

    @Test("A tap writes which action at info, never its title, then runs it")
    func taps() {
        let log = ComponentLog()
        let events = ActionBarEvents(log: log.log)
        var bought = 0
        var added = 0
        ActionBarLook.tap(BarAction(String("Buy Now")) { bought += 1 }, kind: .primary, events: events)
        ActionBarLook.tap(BarAction(String("Add to Cart")) { added += 1 }, kind: .secondary, events: events)
        #expect(bought == 1)
        #expect(added == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "primaryTapped"),
            LogCoverageTests.Written(.info, "secondaryTapped")
        ])
    }

    @Test("Loading is written as it starts and ends, and VoiceOver hears In progress once, as it starts")
    func loadingAnnounced() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        func bar(isLoading: Bool) -> some View {
            ActionBar(isLoading: isLoading, primary: BarAction(String("Send Request")) {})
                .frame(width: 360)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
                .log(log.log)
        }
        let stage = Stage(bar(isLoading: false))
        stage.show(bar(isLoading: true))
        stage.show(bar(isLoading: false))
        #expect(heard.words == ["In progress"])
        #expect(log.written.filter { $0.message.hasPrefix("loading") } == [
            LogCoverageTests.Written(.debug, "loading isOn=true"),
            LogCoverageTests.Written(.debug, "loading isOn=false")
        ])
    }

    /// The bar drew a spinner of its own over its button's hidden title, with its own "In progress", where every other
    /// busy button in the kit keeps its title beside a spinner in its symbol's place (owner, decision 10).
    @Test("While it loads, the primary is the kit's busy button, which alone says In progress")
    func busyButton() {
        let sending = ActionBar(isLoading: true, primary: BarAction(String("Send"), systemImage: "paperplane") {})
        let applied = AppliedAccessibilityReading.values(in: sending.frame(width: 360))
        #expect(applied.contains(ButtonLoadingLook.accessibility(isLoading: true)))
        #expect(applied.count { AccessibilityWords($0).value == "In progress" } == 1)
        #expect(ActionBarLook.buttonAccessibility(isLoading: true).value == nil, "buttonLoading's to say")
    }

    @Test("VoiceOver reads the summary first, as one element, then the buttons, the primary In progress while loading")
    func words() {
        #expect(ActionBarLook.summaryAccessibility.element == .combined)
        #expect(ActionBarLook.summaryAccessibility.sortPriority > 0)
        #expect(ActionBarLook.accessibility.element == .container)
        #expect(ActionBarLook.buttonAccessibility(isLoading: true).activation == nil, "no taps while it loads")
        #expect(ActionBarLook.buttonAccessibility(isLoading: false).activation != nil)
        #expect(
            ActionBarLook.buttonAccessibility(isLoading: false).label == .own,
            "Voice Control names it by its title"
        )
    }

    /// The buttons are the kit's primary and secondary buttons, whose chrome draws the theme's focus ring.
    @Test("As drawn, a group with the summary and each button, each with the chrome that draws the focus ring")
    func drawn() {
        let bar = ActionBar(
            primary: BarAction(String("Buy Now")) {},
            secondary: BarAction(String("Add to Cart"), systemImage: "cart") {}
        ) {
            Text(verbatim: "₹499")
        }
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 360))
        #expect(applied.contains(ActionBarLook.accessibility))
        #expect(applied.contains(ActionBarLook.summaryAccessibility))
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 2)
        let sending = ActionBar(isLoading: true, primary: BarAction(String("Send")) {})
        let loading = AppliedAccessibilityReading.values(in: sending)
        #expect(loading.contains(ButtonLoadingLook.accessibility(isLoading: true)))
    }

    @Test(
        "The summary leads and the buttons trail: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let bar = ActionBar(primary: BarAction(String("Buy Now")) {}) {
            ComponentDirection.probe(ComponentDirection.red)
        }
        .frame(width: 360)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: bar,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A summary and buttons' titles in each script show whole on a narrow phone, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { summary in
            ActionBar(primary: BarAction(String("Buy"), action: {})) { summary }
        }
        try ComponentScripts.expectInside(
            ActionBar(primary: BarAction(String(sample.title)) {}, secondary: BarAction(String(sample.label)) {}),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    /// The bar told its summary by its type: one filled with an `if` that's false still counted, so its buttons kept
    /// their own widths beside an empty summary rather than sharing the bar's.
    @Test("A summary the app fills with nothing, as an `if` that's false, leaves the buttons the bar's width")
    func unfilledSummary() throws {
        let showsTotal = false
        let primary = BarAction(String("Buy Now")) {}
        let secondary = BarAction(String("Add to Cart")) {}
        let unfilled = ActionBar(primary: primary, secondary: secondary) {
            if showsTotal {
                Text(verbatim: "₹499")
            }
        }
        let none = ActionBar(primary: primary, secondary: secondary)
        let filled = ActionBar(primary: primary, secondary: secondary) {
            Text(verbatim: "₹499")
        }
        let unsummarised = try Self.drawn(none)
        #expect(!unsummarised.matches(try Self.drawn(filled)), "a summary of the app's takes the buttons' room")
        #expect(try Self.drawn(unfilled).matches(unsummarised))
    }

    /// `bar` drawn as wide as a phone, in the solid family.
    private static func drawn(_ bar: some View) throws -> Pixels {
        try ComponentDirection.draw(bar.frame(width: 390), in: .solid, direction: .leftToRight)
    }

    @Test("An action that can't be taken yet is disabled on its own, while the other stays live")
    func actionDisabled() {
        let waiting = BarAction(String("Place order"), isEnabled: false) {}
        let live = BarAction(String("Save for Later")) {}
        #expect(ActionBarLook.isDisabled(waiting, isLoading: false))
        #expect(!ActionBarLook.isDisabled(live, isLoading: false))
        #expect(ActionBarLook.isDisabled(live, isLoading: true), "a loading action waits")
        #expect(DisplaySample.allCases.contains(.actionBarPrimaryDisabled), "the gallery shows it")
    }

    /// Its surface stopped above the bottom inset, so content scrolled under it showed through a strip below it.
    @Test("In the screen's bottom safe area inset, its surface reaches the screen's bottom edge")
    func reachesBottomEdge() throws {
        let bar = ActionBar(primary: BarAction(String("Buy Now")) {})
        let screen = try SurfaceSafeAreaTests.screen(with: bar)
        #expect(screen.colour(column: screen.width / 2, row: screen.height - 1).alpha == 255)
    }

    @Test("Its padding and spacing come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ActionBarMetrics(ActionBarTokens(), in: theme)
        let padding = Theme.ControlPadding(vertical: theme.spacing.medium, horizontal: theme.spacing.large)
        #expect(standard.padding == padding)
        #expect(standard.spacing == theme.spacing.medium)
        let custom = ActionBarMetrics(ActionBarTokens(spacing: 20), in: theme)
        #expect(custom.spacing == TokenSafety.length((20 * theme.density.scale).rounded()))
    }
}
