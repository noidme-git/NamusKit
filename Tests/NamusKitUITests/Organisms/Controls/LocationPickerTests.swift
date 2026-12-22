import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where something goes: a saved address, the current location, or a postal code, each in a section under its heading.
@MainActor
struct LocationPickerTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = LocationPickerLook

    static let home = PostalAddress(
        id: "home",
        label: "Home",
        lines: ["12 Lake Road"],
        city: "Bengaluru",
        postalCode: "560001",
        countryCode: "IN"
    )
    static let work = PostalAddress(
        id: "work",
        label: "Work",
        lines: ["4 Hill Street"],
        city: "Chennai",
        countryCode: "IN"
    )

    /// A picker of both addresses, `home` chosen, with the current location at `status` and the postal code, writing
    /// to `log`, as wide as its screen lets it be.
    static func picker(
        addresses: [PostalAddress] = [home, work],
        status: PermissionStatus = .authorized,
        isLocating: Bool = false,
        located: @escaping () -> Void = {},
        settings: @escaping () -> Void = {},
        log: ComponentLog = ComponentLog()
    ) -> some View {
        LocationPicker(Text(verbatim: "Saved addresses"), addresses: addresses, selection: .constant("home"))
            .currentLocation(
                Text(verbatim: "Current location"),
                actionTitle: Text(verbatim: "Use my current location"),
                status: status,
                isLocating: isLocating,
                locate: located,
                openSettings: settings
            )
            .postalCode(
                Text(verbatim: "Postal code"),
                label: Text(verbatim: "PIN code"),
                text: .constant(""),
                actionTitle: Text(verbatim: "Check")
            ) { _ in .accepted() }
            .log(log.log)
    }

    @Test("Before a no it offers the app's locate button; after one the permission screen's words, Settings if it can")
    func locationStates() {
        for status in [PermissionStatus.notDetermined, .authorized, .limited] {
            #expect(Look.location(for: status) == .locate, "\(status)")
        }
        #expect(Look.location(for: .denied) == .turnedOff(offersSettings: true))
        #expect(Look.location(for: .restricted) == .turnedOff(offersSettings: false))
        let denied = Look.turnedOffWords(.denied).map { String(localized: $0) }
        #expect(denied == "It's turned off. You can turn it on in Settings.", "the permission screen's words")
        let restricted = Look.turnedOffWords(.restricted).map { String(localized: $0) }
        #expect(restricted == "This device doesn't allow it, so it can't be turned on here.")
        #expect(Look.turnedOffWords(.authorized) == nil)
        #expect(String(localized: Look.settingsWords) == "Open Settings", "the permission screen's word, one owner")
    }

    @Test("Choosing a saved address writes its place at info, never the address; one it lacks changes nothing")
    func choose() {
        let log = ComponentLog()
        let events = LocationPickerEvents(log: log.log)
        let selection = HeldValue<PostalAddress.ID?>(nil)
        Look.choose("work", in: [Self.home, Self.work], selection: selection.binding, events: events)
        #expect(selection.value == "work")
        Look.choose("gone", in: [Self.home, Self.work], selection: selection.binding, events: events)
        #expect(selection.value == "work")
        #expect(log.written == [Written(.info, "addressChosen index=1")])
    }

    @Test("Locate, a no shown and Settings are written; a postal code's check by its result alone, never the code")
    func written() async throws {
        let log = ComponentLog()
        let events = LocationPickerEvents(log: log.log)
        var located = 0
        Look.locate(isLocating: false, events: events) { located += 1 }
        Look.locate(isLocating: true, events: events) { located += 1 }
        #expect(located == 1, "nothing runs while the app locates")
        Look.locationShown(.authorized, events: events)
        Look.locationShown(.denied, events: events)
        Look.locationShown(.restricted, events: events)
        Look.openSettings(events: events) {}
        let accepted = try await Look.check("560001", events: events) { _ in .accepted(Text(verbatim: "Bengaluru")) }
        if case .accepted = accepted {} else { Issue.record("the app's answer comes back as it is") }
        _ = try await Look.check("744101", events: events) { _ in
            .rejected(ValidationMessage(String("We don't deliver here yet"), reason: .unavailable))
        }
        await #expect(throws: LocationFailure.self) {
            _ = try await Look.check("1", events: events) { _ in throw LocationFailure.offline }
        }
        #expect(log.written == [
            Written(.info, "locateTapped"),
            Written(.warning, "locationDenied status=denied"),
            Written(.warning, "locationDenied status=restricted"),
            Written(.info, "settingsTapped"),
            Written(.info, "postalCodeChecked result=accepted"),
            Written(.info, "postalCodeChecked result=rejected")
        ])
    }

    @Test("VoiceOver reads three sections under their headings: the saved addresses, the current location, the code")
    func sections() {
        let applied = AppliedAccessibilityReading.values(in: Self.picker().frame(width: 360))
        #expect(applied.filter { $0 == SectionHeaderLook.titleAccessibility }.count == 3)
        #expect(applied.contains(ChoiceGroupLook.accessibility(title: Text(verbatim: "Saved addresses"))))
        let chosen = ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true)
        #expect(applied.contains(chosen), "the chosen address reads selected")
        #expect(applied.contains(Look.locateAccessibility), "the app's locate button")
        #expect(applied.contains(ButtonLoadingLook.accessibility(isLoading: false)))
        #expect(applied.contains(CheckedFieldLook.actionAccessibility(isChecking: false)), "the code's Check")
    }

    @Test("With none saved, the saved addresses' section is left out, heading and all")
    func noneSaved() {
        let applied = AppliedAccessibilityReading.values(in: Self.picker(addresses: []).frame(width: 360))
        #expect(applied.filter { $0 == SectionHeaderLook.titleAccessibility }.count == 2)
        #expect(!applied.contains(ChoiceGroupLook.accessibility(title: Text(verbatim: "Saved addresses"))))
    }

    /// The busy button took VoiceOver's double tap, Voice Control and Full Keyboard Access: they ran the app's locate a
    /// second time and wrote a second tap.
    @Test("While the app locates, its button reads In progress and takes no taps, however it's asked")
    func locating() throws {
        let log = ComponentLog()
        var located = 0
        let busy = DrawnAccessibility(Self.picker(isLocating: true, located: { located += 1 }, log: log))
        #expect(busy.applied.contains(ButtonLoadingLook.accessibility(isLoading: true)))
        try busy.activate { $0 == Look.locateAccessibility }
        #expect(located == 0, "the app's locate runs once, from the tap that started it")
        let own = log.sink.entries.filter { $0.category == LocationPickerEvents.category }.map(Written.init)
        #expect(own.isEmpty, "no second tap written")
    }

    @Test("Turned off, Open Settings runs the app's way there and is written; the device's own no offers nothing")
    func turnedOff() throws {
        let log = ComponentLog()
        var opened = 0
        let denied = DrawnAccessibility(Self.picker(status: .denied, settings: { opened += 1 }, log: log))
        #expect(!denied.applied.contains(Look.locateAccessibility), "no locate button")
        try denied.activate { $0 == Look.settingsAccessibility }
        #expect(opened == 1)
        let own = log.sink.entries.filter { $0.category == LocationPickerEvents.category }.map(Written.init)
        #expect(own == [Written(.warning, "locationDenied status=denied"), Written(.info, "settingsTapped")])
        let restricted = AppliedAccessibilityReading.values(in: Self.picker(status: .restricted))
        #expect(!restricted.contains(Look.settingsAccessibility), "nothing a person can change")
        #expect(!restricted.contains(Look.locateAccessibility))
    }

    @Test("Activating the locate button runs the app's locate and writes it")
    func locateDrawn() throws {
        let log = ComponentLog()
        var located = 0
        try DrawnAccessibility(Self.picker(located: { located += 1 }, log: log)).activate {
            $0 == Look.locateAccessibility
        }
        #expect(located == 1)
        let own = log.sink.entries.filter { $0.category == LocationPickerEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "locateTapped")])
    }

    @Test(
        "It draws whole from the leading edge, in every theme and either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.picker().padding(20),
            width: 400,
            height: 900,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            Self.picker(status: .denied).padding(20),
            width: 400,
            height: 900,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text sizes it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(Self.picker(), textSize: textSize, width: ComponentScripts.narrowWidth)
        try ComponentScripts.expectInside(
            Self.picker(status: .denied),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    private enum LocationFailure: Error {
        case offline
    }
}
