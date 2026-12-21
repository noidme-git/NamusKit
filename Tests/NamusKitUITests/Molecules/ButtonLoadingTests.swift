import SwiftUI
import Testing
@testable import NamusKitUI

/// The kit's button styles while the app works on a button's action: `buttonLoading(_:)`.
@MainActor
struct ButtonLoadingTests {
    static let english = Locale(identifier: "en_IN")

    /// One of the kit's button styles, by name, so a test runs for each.
    enum Style: String, CaseIterable {
        case primary
        case secondary
        case floating
    }

    /// A button in `style`, with `label`, working on its action while `isLoading`.
    @ViewBuilder
    static func button(_ style: Style, isLoading: Bool, @ViewBuilder label: () -> some View) -> some View {
        let button = Button {} label: { label() }
        switch style {
        case .primary: button.buttonStyle(.primary).buttonLoading(isLoading)
        case .secondary: button.buttonStyle(.secondary).buttonLoading(isLoading)
        case .floating: button.buttonStyle(.floating).buttonLoading(isLoading)
        }
    }

    /// A label of words in the red probe and a symbol in the blue one.
    static func labelled() -> some View {
        Label {
            ComponentDirection.probe(ComponentDirection.red)
        } icon: {
            Image(systemName: "location.fill").foregroundStyle(Color(ComponentDirection.blue))
        }
    }

    /// Words in the red probe, without a symbol.
    static func wordsAlone() -> some View {
        ComponentDirection.probe(ComponentDirection.red)
    }

    /// The red probe while the environment here is enabled, the blue one while it isn't: what the button's action sees.
    struct EnabledProbe: View {
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            ComponentDirection.probe(isEnabled ? ComponentDirection.red : ComponentDirection.blue)
        }
    }

    static func draw(_ view: some View) throws -> Pixels {
        try ComponentDirection.draw(view, in: .solid, direction: .leftToRight)
    }

    @Test("While loading, VoiceOver hears In progress as the button's value, and its name stays the button's own")
    func words() {
        let loading = AppliedAccessibilityReading.values(
            in: Button(String("Use my current location")) {}.buttonStyle(.secondary).buttonLoading(true)
        )
        let busy = ButtonLoadingLook.accessibility(isLoading: true)
        #expect(loading.contains(busy))
        #expect(AccessibilityWords(busy).value == "In progress")
        #expect(busy.label == .own, "Voice Control still answers to the button's words")
        let idle = AppliedAccessibilityReading.values(
            in: Button(String("Use my current location")) {}.buttonStyle(.secondary).buttonLoading(false)
        )
        #expect(!idle.contains(busy))
    }

    @Test("In progress is announced once, as loading starts: not again while it lasts, nor as it ends")
    func announcedOnce() {
        let heard = HeardAnnouncements()
        func button(isLoading: Bool) -> some View {
            Button(String("Use my current location")) {}
                .buttonStyle(.secondary)
                .buttonLoading(isLoading)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
        }
        let stage = Stage(button(isLoading: false))
        stage.show(button(isLoading: true))
        stage.show(button(isLoading: true))
        stage.show(button(isLoading: false))
        #expect(heard.words == ["In progress"])
        stage.show(button(isLoading: true))
        #expect(heard.words == ["In progress", "In progress"], "a second wait is announced again")
    }

    @Test("While loading, the button takes no taps", arguments: Style.allCases)
    func takesNoTaps(style: Style) throws {
        func label() -> some View {
            Label { EnabledProbe() } icon: { Image(systemName: "location.fill") }
        }
        let idle = try Self.draw(Self.button(style, isLoading: false, label: label))
        #expect(!idle.rows(showing: ComponentDirection.red).isEmpty, "enabled while idle")
        let loading = try Self.draw(Self.button(style, isLoading: true, label: label))
        #expect(!loading.rows(showing: ComponentDirection.blue).isEmpty, "not enabled while loading")
    }

    @Test("A spinner takes the symbol's place, and the words stay where they were", arguments: Style.allCases)
    func spinnerInTheSymbolsPlace(style: Style) throws {
        let idle = try Self.draw(Self.button(style, isLoading: false, label: Self.labelled))
        #expect(!idle.rows(showing: ComponentDirection.blue).isEmpty, "the symbol shows while idle")
        let loading = try Self.draw(Self.button(style, isLoading: true, label: Self.labelled))
        #expect(loading.rows(showing: ComponentDirection.blue).isEmpty, "the symbol gives way to the spinner")
        #expect(!loading.rows(showing: ComponentDirection.red).isEmpty, "the words stay")
        #expect(
            loading.centreColumn(of: ComponentDirection.red) == idle.centreColumn(of: ComponentDirection.red),
            "in the same place"
        )
    }

    @Test("Words without a symbol wait behind the spinner, which keeps their room", arguments: Style.allCases)
    func wordsWithoutASymbol(style: Style) throws {
        let loading = try Self.draw(Self.button(style, isLoading: true, label: Self.wordsAlone))
        #expect(loading.rows(showing: ComponentDirection.red).isEmpty)
    }

    @Test("The button keeps its size while it loads, with a symbol or without", arguments: Style.allCases)
    func keepsItsSize(style: Style) throws {
        for label in [AnyView(Self.labelled()), AnyView(Self.wordsAlone())] {
            let idle = try Self.draw(Self.button(style, isLoading: false) { label })
            let loading = try Self.draw(Self.button(style, isLoading: true) { label })
            #expect(loading.width == idle.width)
            #expect(loading.height == idle.height)
        }
    }

    @Test("A loading button keeps the look of one that can be tapped: its fill doesn't turn neutral")
    func keepsItsLook() throws {
        let accent = Theme.solid.palette(for: .light).accent.fill
        let loading = try Self.draw(Self.button(.primary, isLoading: true, label: Self.labelled))
        #expect(!loading.rows(showing: accent).isEmpty)
        let disabled = try Self.draw(Button {} label: { Self.labelled() }.buttonStyle(.primary).disabled(true))
        #expect(disabled.rows(showing: accent).isEmpty, "a disabled one turns neutral")
    }
}
