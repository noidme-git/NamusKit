import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The gallery's shell: the settings it draws a page with, the names its menus show, what it writes as the page
/// appears, switches and goes, and the console it feeds only through the log it's given.
@MainActor
struct PageShellTests {
    @Test("A state's name reads as words in the State menu", arguments: [
        ("outOfStock", "Out of stock"),
        ("results", "Results"),
        ("payOnDeliveryUnavailable", "Pay on delivery unavailable"),
        ("productGrid", "Product grid")
    ])
    func names(name: String, words: String) {
        #expect(PageNames.words(name) == words)
    }

    @Test("Each page is listed once, by its name in words")
    func pages() {
        #expect(PageSample.allCases.map(\.title) == [
            "Product grid", "Product detail", "Cart", "Checkout", "Outcome",
            "Profile detail", "Discovery", "Requests", "Profile edit", "Notifications",
            "Conversation", "Inbox", "Call", "Calls", "Info",
            "Settings", "Sign in", "Onboarding", "Search", "Lock",
            "Share code", "Order detail", "Reviews", "Match list", "Delete account",
            "Seller chat", "Match chat", "Chat media", "Media send", "Place picker",
            "History", "Returns", "Product search", "Landing", "Home",
            "Wishlist", "Updates", "Deals", "Store"
        ])
        #expect(ProductGridState.results.title == "Results")
    }

    /// The folders were checked against a copy of `folder`'s own list, so a page filed in the wrong folder passed.
    @Test("Each page is listed under the folder its source sits in", arguments: PageSample.allCases)
    func folder(sample: PageSample) throws {
        let pages = try KitSources.files(withExtension: "swift", in: KitSources.gallery)
        let page = "\(sample.rawValue.prefix(1).uppercased())\(sample.rawValue.dropFirst())Page"
        let declaring = pages.filter { file in
            file.text.matches(of: /^struct (\w+): View/.anchorsMatchLineEndings()).contains { $0.output.1 == page }
        }
        #expect(declaring.count == 1, "one file declares \(page)")
        let file = try #require(declaring.first)
        let folder = sample.folder.rawValue
        let expected = "\(folder.prefix(1).uppercased())\(folder.dropFirst())"
        #expect(file.path.split(separator: "/").dropLast().last.map(String.init) == expected)
    }

    @Test("By default the page is drawn in the glass family, light, left to right, with nothing forced on")
    func defaults() {
        let settings = PageSettings()
        #expect(settings.family == .glass)
        #expect(settings.colorScheme == .light)
        #expect(settings.layoutDirection == .leftToRight)
        #expect(settings.forced.isEmpty)
        #expect(settings.textSizes == DynamicTypeSize.xSmall ... .accessibility5, "the system's own text size holds")
    }

    @Test("Each accessibility switch forces its setting on, and the largest text pins the text size")
    func switches() {
        var settings = PageSettings()
        settings.increasesContrast = true
        settings.reducesTransparency = true
        settings.reducesMotion = true
        settings.differentiatesWithoutColor = true
        settings.usesLargestText = true
        settings.isRightToLeft = true
        #expect(settings.forced == [
            .increasesContrast, .reducesTransparency, .reducesMotion, .differentiatesWithoutColor
        ])
        #expect(settings.textSizes == DynamicTypeSize.accessibility5 ... .accessibility5)
        #expect(settings.layoutDirection == .rightToLeft)
    }

    @Test("The views below the shell's settings are drawn in its family, appearance, direction and text size")
    func settingsApply() throws {
        var settings = PageSettings()
        settings.family = .outlined
        settings.colorScheme = .dark
        settings.increasesContrast = true
        settings.differentiatesWithoutColor = true
        settings.usesLargestText = true
        settings.isRightToLeft = true
        let probe = EnvironmentProbe()
        _ = ImageRenderer(content: EnvironmentProbeView(probe: probe).pageSettings(settings)).cgImage
        let read = try #require(probe.read)
        #expect(read.theme.theme == Theme.Family.outlined.theme)
        #expect(read.theme.settings.increasesContrast)
        #expect(read.theme.settings.differentiatesWithoutColor)
        #expect(read.appearance == Appearance(colorScheme: .dark, contrast: .increased))
        #expect(read.direction == .rightToLeft)
        #expect(read.textSize == .accessibility5)
    }

    @Test("Without the largest text, the text size the views were given holds")
    func textSizeHolds() throws {
        let probe = EnvironmentProbe()
        _ = ImageRenderer(
            content: EnvironmentProbeView(probe: probe)
                .pageSettings(PageSettings())
                .environment(\.dynamicTypeSize, .xxLarge)
        ).cgImage
        #expect(try #require(probe.read).textSize == .xxLarge)
    }

    @Test("It writes the page and its state as it appears, each state and look it switches to, and the page going")
    func events() {
        let log = ComponentLog()
        let written = LogCoverageTests.drivePage(log.log)
        #expect(PageChecks.written(log.sink.entries, in: PageEvents.category) == written)
        PageChecks.expectNothingPrivate(in: log.sink.entries, hiding: [Written.appText])
    }

    @Test("An accessibility setting switched on writes nothing: the log never says what a person might need")
    func accessibilityIsNeverWritten() {
        let log = ComponentLog()
        var settings = PageSettings()
        let stage = Stage(Self.shell(.results, settings, log: log.log))
        settings.increasesContrast = true
        settings.reducesMotion = true
        settings.usesLargestText = true
        settings.isRightToLeft = true
        stage.show(Self.shell(.results, settings, log: log.log))
        #expect(PageChecks.written(log.sink.entries, in: PageEvents.category) == [
            Written(.notice, "appeared page=productGrid state=results family=glass appearance=light")
        ])
    }

    @Test("Given the console's log, the console holds the shell's entries and the page's own, newest last")
    func consoleHoldsThePage() {
        let console = PageConsole()
        _ = Stage(
            PageShell(.productGrid, state: .constant(ProductGridState.results), settings: .constant(PageSettings()),
                      console: console) { state in
                ProductGridPage(state: state)
            }
            .frame(width: PhoneScreen.width, height: PhoneScreen.height)
            .log(console.log)
        )
        console.refresh()
        let categories = Set(console.lines.map(\.entry.category))
        #expect(categories.contains(PageEvents.category))
        #expect(categories.contains(GridTemplateEvents.category))
        #expect(console.lines.map(\.id) == Array(0..<console.lines.count), "numbered in the order written")
    }

    @Test("Drawn under a disabled log, the shell feeds its console nothing: entries go only where the log sends them")
    func disabledLogFeedsNothing() {
        let console = PageConsole()
        _ = Stage(
            PageShell(.productGrid, state: .constant(ProductGridState.results), settings: .constant(PageSettings()),
                      console: console) { state in
                ProductGridPage(state: state)
            }
            .frame(width: PhoneScreen.width, height: PhoneScreen.height)
            .log(.disabled)
        )
        console.refresh()
        #expect(console.lines.isEmpty)
    }

    @Test("The switchers sit outside the page's navigation stack, so pages pushed onto it keep them: Log is drawn")
    func switchersOutsideTheStack() {
        func logButtons(console: PageConsole?) -> Int {
            let shell = PageShell(.cart, state: .constant(CartState.lines), settings: .constant(PageSettings()),
                                  console: console) { state in
                CartPage(state: state)
            }
            let drawn = shell.frame(width: PhoneScreen.width, height: PhoneScreen.height)
            return AppliedAccessibilityReading.values(in: drawn).count { $0.spokenGivenLabel == "Log" }
        }
        #expect(logButtons(console: PageConsole()) == 1)
        #expect(logButtons(console: nil) == 0, "no console, no Log button")
    }

    @Test("The shell draws its page inside a phone's screen in both directions")
    func draws() throws {
        try PhoneScreen.expectDraws(
            PageShell(.cart, state: .constant(CartState.lines), settings: .constant(PageSettings())) { state in
                CartPage(state: state)
            }
        )
    }

    /// The shell around a page of the app's own words, in `state` with `settings`, under `log`.
    private static func shell(
        _ state: ProductGridState,
        _ settings: PageSettings,
        isShown: Bool = true,
        log: Log
    ) -> some View {
        Shown(isShown: isShown) {
            PageShell(.productGrid, state: .constant(state), settings: .constant(settings)) { _ in
                Text(verbatim: Written.appText)
            }
        }
        .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        .log(log)
    }
}

/// What a probe view read from the environment it was drawn in.
@MainActor
private final class EnvironmentProbe {
    struct Read {
        let theme: ResolvedTheme
        let appearance: Appearance
        let direction: LayoutDirection
        let textSize: DynamicTypeSize
    }

    var read: Read?
}

/// Records the environment it's drawn in.
private struct EnvironmentProbeView: View {
    let probe: EnvironmentProbe

    @Environment(\.self) private var environment

    var body: some View {
        Text(verbatim: record())
    }

    private func record() -> String {
        probe.read = EnvironmentProbe.Read(
            theme: environment.resolvedTheme,
            appearance: Appearance(environment),
            direction: environment.layoutDirection,
            textSize: environment.dynamicTypeSize
        )
        return "probe"
    }
}
