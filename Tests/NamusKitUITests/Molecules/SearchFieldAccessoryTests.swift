import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A search field with buttons of the app's inside its trailing edge, such as a microphone and a camera: read after
/// the field, by name, at most two, one the app can't use dimmed with its reason, and under the field at the
/// accessibility text sizes.
@MainActor
struct SearchFieldAccessoryTests {
    /// A field of the app's, with `accessories` inside it.
    static func field(_ accessories: [SearchField.Accessory], text: String = "") -> SearchField {
        SearchField(String("Search products"), text: .constant(text), accessories: accessories)
    }

    /// The app's microphone button, which runs `perform`, dimmed with `reason` where it gives one.
    static func microphone(
        reason: Text? = nil,
        perform: @escaping @MainActor () -> Void = {}
    ) -> SearchField.Accessory {
        SearchField.Accessory(String("Microphone"), systemImage: "mic", disabledReason: reason, perform: perform)
    }

    /// The app's camera button, which runs `perform`.
    static func camera(perform: @escaping @MainActor () -> Void = {}) -> SearchField.Accessory {
        SearchField.Accessory(String("Camera"), systemImage: "camera", perform: perform)
    }

    /// The names VoiceOver reads of the accessories `field` draws, in the order it reads them.
    static func accessoryNames(in field: some View) -> [String] {
        AppliedAccessibilityReading.values(in: field).compactMap { $0.label.words?.spokenEnglish }
    }

    @Test("VoiceOver reads the field first, then each accessory by name, in the order the app gave them")
    func readsAfterTheField() throws {
        let applied = AppliedAccessibilityReading.values(in: Self.field([Self.microphone(), Self.camera()]))
        #expect(applied.compactMap { $0.label.words?.spokenEnglish } == ["Microphone", "Camera"])
        let field = try #require(applied.firstIndex(of: SearchFieldLook.fieldAccessibility))
        let microphone = try #require(applied.firstIndex { $0.label.words?.spokenEnglish == "Microphone" })
        #expect(field < microphone)
    }

    @Test("At most two accessories show: any more are left out")
    func atMostTwo() {
        let assistant = SearchField.Accessory(String("Assistant"), systemImage: "sparkles") {}
        let three = [Self.microphone(), Self.camera(), assistant]
        #expect(SearchFieldLook.shownAccessories(three).count == 2)
        #expect(Self.accessoryNames(in: Self.field(three)) == ["Microphone", "Camera"])
    }

    /// The field knows its accessories by their symbols, and drew a second one with a symbol the first had, which
    /// SwiftUI can't tell apart from it.
    @Test("Of accessories with one symbol only the first shows, and the next with a symbol of its own takes the place")
    func repeatedSymbol() {
        let second = SearchField.Accessory(String("Dictation"), systemImage: "mic") {}
        let given = [Self.microphone(), second, Self.camera()]
        #expect(SearchFieldLook.shownAccessories(given).map(\.id) == ["mic", "camera"])
        #expect(Self.accessoryNames(in: Self.field(given)) == ["Microphone", "Camera"])
    }

    @Test("The accessories stay beside the clear button while there are words to clear")
    func besideTheClearButton() {
        let names = Self.accessoryNames(in: Self.field([Self.microphone()], text: "Red shoes"))
        #expect(names == ["Clear Text", "Microphone"])
    }

    @Test("An accessory the app can't use reads its name, then the app's reason, and does nothing when activated")
    func unavailable() throws {
        let log = ComponentLog()
        var runs = 0
        let reason = Text(verbatim: "Microphone access is off in Settings")
        let field = Self.field([Self.microphone(reason: reason) { runs += 1 }]).log(log.log)
        let drawn = DrawnAccessibility(field)
        #expect(drawn.applied.contains(DisabledReasonLook.accessibility(reason)))
        try drawn.activate(named: "Microphone")
        #expect(runs == 0, "a dimmed accessory never runs")
        #expect(log.sink.entries.allSatisfy { $0.category != SearchFieldEvents.category }, "no tap written")
    }

    /// The two forms a field takes: one people type in, and the button that opens the app's search.
    enum FieldForm: CaseIterable {
        case typing
        case button
    }

    /// A field of `form`, with `accessories` inside it.
    static func field(_ accessories: [SearchField.Accessory], form: FieldForm) -> SearchField {
        switch form {
        case .typing: field(accessories)
        case .button: SearchField(String("Search products"), accessories: accessories) {}
        }
    }

    /// A dimmed accessory said why only to VoiceOver, as a hint, and to a pointer's tooltip: a touch showed nothing.
    /// Only the typing field was drawn, so the button form could lose the reason with every test still passing.
    @Test(
        "A dimmed accessory's reason shows under the field and under its button form, as a disabled reason does",
        arguments: FieldForm.allCases, [DynamicTypeSize.large, .accessibility2]
    )
    func reasonShowsUnderTheField(form: FieldForm, size: DynamicTypeSize) throws {
        func drawn(reason: Text?) throws -> Pixels {
            let field = Self.field([Self.microphone(reason: reason), Self.camera()], form: form)
                .frame(width: 300)
                .environment(\.dynamicTypeSize, size)
            return try ComponentDirection.draw(field, in: .solid, direction: .leftToRight)
        }
        let dimmed = try drawn(reason: Text(verbatim: "Microphone access is off in Settings"))
        let usable = try drawn(reason: nil)
        #expect(dimmed.height > usable.height, "\(form), \(size): \(dimmed.height) against \(usable.height)")
    }

    @Test("A dimmed accessory's reason is written as it shows, at debug, never its words; again only once it's back")
    func reasonWritten() {
        let log = ComponentLog()
        let reason = Text(verbatim: "Microphone access is off in Settings")
        func written() -> [Written] {
            log.sink.entries.filter { $0.category == DisabledReasonEvents.category }.map(Written.init)
        }
        let stage = Stage(Self.field([Self.microphone(reason: reason), Self.camera()]).log(log.log))
        #expect(written() == [Written(.debug, "shown")])
        stage.show(Self.field([Self.microphone(reason: Text(verbatim: "Off")), Self.camera()]).log(log.log))
        #expect(written().count == 1, "still dimmed, for other words")
        stage.show(Self.field([Self.microphone(), Self.camera()]).log(log.log))
        #expect(written().count == 1, "usable again")
        stage.show(Self.field([Self.microphone(reason: reason), Self.camera()]).log(log.log))
        #expect(written().count == 2, "dimmed again")
        _ = Stage(Self.field([Self.camera()]).log(log.log))
        #expect(written().count == 2, "none usable")
    }

    @Test("An accessory the app can use reads no reason")
    func available() {
        let applied = AppliedAccessibilityReading.values(in: Self.field([Self.camera()]))
        #expect(!applied.contains { $0.hint != nil })
    }

    @Test("Tapping an accessory writes its place among them, never its name, then runs it")
    func tapWritesItsPlace() throws {
        let log = ComponentLog()
        var tapped: [String] = []
        let field = Self.field([
            Self.microphone { tapped.append("microphone") },
            Self.camera { tapped.append("camera") }
        ]).log(log.log)
        try DrawnAccessibility(field).activate(named: "Camera")
        #expect(tapped == ["camera"])
        #expect(log.written == [
            Written(.info, "tapped style=borderless role=none"),
            Written(.info, "accessoryTapped index=1")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("Camera") })
    }

    /// The accessories were known by their place, so as an app dropped the microphone the camera took its identity,
    /// and with it the microphone's focus and press state.
    @Test("Each accessory is known by what it is, not its place, so one keeps its button as another comes or goes")
    func knownByWhatItIs() throws {
        let path = "Molecules/SearchField+Accessory.swift"
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        #expect(!KitSources.code(of: file.text).contains("id: \\.offset"), "not by its place among them")
        let withMicrophone = SearchFieldLook.shownAccessories([Self.microphone(), Self.camera()]).map(\.id)
        let alone = SearchFieldLook.shownAccessories([Self.camera()]).map(\.id)
        #expect(withMicrophone == ["mic", "camera"])
        #expect(alone == ["camera"], "the camera is the same button with the microphone or without it")
    }

    /// The app's reason for a dimmed accessory reached only VoiceOver: a person with a pointer saw a dimmed microphone
    /// and no reason anywhere.
    @Test("A pointer's tooltip shows a dimmed accessory's name, then the app's reason; one it can run, its name")
    func tooltip() throws {
        let reason = Text(verbatim: "Microphone access is off in Settings")
        let dimmed = try #require(SearchFieldLook.tooltip(title: Text(verbatim: "Microphone"), reason: reason))
        #expect(dimmed.spokenWords == "Microphone, Microphone access is off in Settings")
        #expect(SearchFieldLook.tooltip(title: Text(verbatim: "Camera"), reason: nil) == nil)
        func button(_ title: String, tooltip: Text?) -> IconButton {
            IconButton(
                title: Text(verbatim: title), systemImage: "mic", style: .borderless, role: nil, tooltip: tooltip
            ) {}
        }
        #expect(button("Microphone", tooltip: dimmed).help.spokenWords == dimmed.spokenWords)
        #expect(button("Camera", tooltip: nil).help.spokenWords == "Camera", "the button's name alone")
    }

    @Test("The accessories sit inside the field's line, and under it at the accessibility text sizes")
    func placement() {
        #expect(SearchFieldAccessories.Placement.inside.shows(stacksContent: false))
        #expect(!SearchFieldAccessories.Placement.under.shows(stacksContent: false))
        #expect(!SearchFieldAccessories.Placement.inside.shows(stacksContent: true))
        #expect(SearchFieldAccessories.Placement.under.shows(stacksContent: true))
    }

    @Test("Drawn, the accessory shares the magnifying glass's line, and goes under it at the accessibility sizes",
          arguments: [DynamicTypeSize.large, .accessibility2])
    func drawnPlacement(size: DynamicTypeSize) throws {
        let family = Theme.Family.solid
        let palette = family.theme.palette(for: .light)
        let field = Self.field([Self.camera()])
            .frame(width: 300)
            .environment(\.dynamicTypeSize, size)
        let pixels = try ComponentDirection.draw(field, in: family, direction: .leftToRight)
        let glass = pixels.rows(showing: palette.icon)
        let accessory = pixels.rows(showing: palette.accent.text)
        let glassBottom = try #require(glass.last)
        let accessoryTop = try #require(accessory.first)
        if size.isAccessibilitySize {
            #expect(accessoryTop > glassBottom, "under the field: \(accessoryTop) after \(glassBottom)")
        } else {
            #expect(accessoryTop < glassBottom, "on the field's line: \(accessoryTop) before \(glassBottom)")
        }
    }

    @Test("The accessories sit at the trailing edge, after the magnifying glass, in both directions, in every theme",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func trailing(family: Theme.Family, direction: LayoutDirection) throws {
        let palette = family.theme.palette(for: .light)
        let field = Self.field([Self.camera()]).frame(width: 300)
        try ComponentDirection.expect(palette.icon, before: palette.accent.text, in: field, family: family,
                                      direction: direction)
    }

    @Test("A field with accessories draws inside its frame in every theme and both directions",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        let field = VStack {
            Self.field([Self.microphone(), Self.camera()])
            Self.field([Self.microphone(reason: Text(verbatim: "Off"))], text: "Red shoes")
        }
        // As tall as the fields are: a fixed height held them on the Mac, and iOS's larger text draws them taller.
        try ComponentDirection.expectDraws(field, width: 300, height: nil, family: family, direction: direction)
    }
}
