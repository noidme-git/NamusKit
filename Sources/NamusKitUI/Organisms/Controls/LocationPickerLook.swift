import NamusKitCore
import SwiftUI

/// What a location picker offers for the person's current location, what VoiceOver and its actions run, what a choice,
/// the locate button, Open Settings and a code's check do, and its words.
///
/// Pure value code but ``choose(_:in:selection:events:)``, ``locate(isLocating:events:locate:)``,
/// ``openSettings(events:openSettings:)``, ``locationShown(_:events:)`` and ``check(_:events:check:)``, which write to
/// the log.
enum LocationPickerLook {
    /// What the current location's section offers.
    enum Location: Equatable {
        /// The app's button, which finds the location, asking the system first where it hasn't asked.
        case locate
        /// The location is turned off: the permission screen's words for that, with Open Settings where the person can
        /// change it there.
        case turnedOff(offersSettings: Bool)
    }

    /// What activating one of the picker's own buttons asks for, as VoiceOver, Voice Control and Full Keyboard Access
    /// do: what its tap does, written alike.
    enum Action: Hashable, Sendable {
        /// Find the current location.
        case locate
        /// Open the app's page in Settings.
        case openSettings
    }

    /// The symbol before the locate button's words, which a spinner takes the place of while the app locates.
    static let locateSymbol = "location"

    /// What VoiceOver hears of the locate button besides its words, the app's: activating it locates, as a tap does.
    static let locateAccessibility = ViewAccessibility(activation: ViewAccessibility.ActionValue(Action.locate))

    /// What VoiceOver hears of Open Settings besides its words: activating it opens Settings, as a tap does.
    static let settingsAccessibility = ViewAccessibility(activation: ViewAccessibility.ActionValue(Action.openSettings))

    /// What the section offers at `status`: the locate button before a no, and while any of the location is allowed;
    /// after a no, the words for that with Open Settings; where the device doesn't allow it, the words alone.
    static func location(for status: PermissionStatus) -> Location {
        switch status {
        case .notDetermined, .authorized, .limited: .locate
        case .denied: .turnedOff(offersSettings: true)
        case .restricted: .turnedOff(offersSettings: false)
        }
    }

    /// What the section says while the location is turned off at `status`: the permission screen's words, one owner of
    /// them; nil where it isn't.
    static func turnedOffWords(_ status: PermissionStatus) -> LocalizedStringResource? {
        guard case .turnedOff = location(for: status) else { return nil }
        return PermissionPromptLook.note(for: status)
    }

    /// "Open Settings": the permission screen's word.
    static var settingsWords: LocalizedStringResource {
        PermissionPromptLook.words(for: .openSettings)
    }

    /// Chooses the address `id` of `addresses` in `selection`, written to `events` by its place first. An `id` the
    /// picker lacks, or none, changes nothing.
    static func choose(
        _ id: PostalAddress.ID?,
        in addresses: [PostalAddress],
        selection: Binding<PostalAddress.ID?>,
        events: LocationPickerEvents
    ) {
        guard let id, let index = addresses.firstIndex(where: { $0.id == id }) else { return }
        events.addressChosen(index: index)
        selection.wrappedValue = id
    }

    /// What the locate button does, however it's asked: writes the tap, then runs the app's `locate`. While the app
    /// `isLocating` it does nothing, writes nothing and runs nothing, so a second locate never starts beside the first.
    static func locate(isLocating: Bool, events: LocationPickerEvents, locate: () -> Void) {
        guard !isLocating else { return }
        events.locateTapped()
        locate()
    }

    /// What Open Settings does: writes the tap, then runs the app's `openSettings`.
    static func openSettings(events: LocationPickerEvents, openSettings: () -> Void) {
        events.settingsTapped()
        openSettings()
    }

    /// The section showed the location at `status`: a warning where it's turned off; nothing otherwise.
    static func locationShown(_ status: PermissionStatus, events: LocationPickerEvents) {
        guard case .turnedOff = location(for: status) else { return }
        events.locationDenied(status: status)
    }

    /// Checks `code` with the app's `check` and gives its answer back, written to `events` by whether the app accepted
    /// it, never the code; a check that throws is rethrown, for the field to say and write.
    @MainActor
    static func check(
        _ code: String,
        events: LocationPickerEvents,
        check: @MainActor (String) async throws -> CheckedField.Outcome
    ) async throws -> CheckedField.Outcome {
        let outcome = try await check(code)
        switch outcome {
        case .accepted: events.postalCodeChecked(.accepted)
        case .rejected: events.postalCodeChecked(.rejected)
        }
        return outcome
    }
}

/// What a location picker writes to the log, under "ui.location-picker": the address a person chooses, by its place;
/// a tap on the locate button and on Open Settings; the location shown turned off, with its status; and each code's
/// check, by whether the app accepted it. Never an address, a code, a place or the app's words.
struct LocationPickerEvents {
    /// What the app answered for a code.
    enum CheckResult: CaseIterable {
        /// It serves the code.
        case accepted
        /// It refused the code.
        case rejected
    }

    private let log: Log

    /// The category its entries carry.
    static let category = "ui.location-picker"

    /// Events written to `log`, under the picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the saved address at `index`.
    func addressChosen(index: Int) {
        log.info("addressChosen index=\(index)")
    }

    /// A person tapped the locate button.
    func locateTapped() {
        log.info("locateTapped")
    }

    /// The location showed turned off, at `status`.
    func locationDenied(status: PermissionStatus) {
        log.warning("locationDenied status=\(name: status)")
    }

    /// A person tapped Open Settings.
    func settingsTapped() {
        log.info("settingsTapped")
    }

    /// The app's check of a code ended with `result`.
    func postalCodeChecked(_ result: CheckResult) {
        log.info("postalCodeChecked result=\(name: result)")
    }
}

/// A location picker's current location, as the app adds it: its heading, its button's words, the permission's status,
/// whether the app is locating, and its actions.
struct LocationPickerLocation {
    let title: Text
    let actionTitle: Text
    let status: PermissionStatus
    let isLocating: Bool
    let locate: () -> Void
    let openSettings: () -> Void
}

/// A location picker's postal code, as the app adds it: its heading, the field's name, the code, the check's word, and
/// the app's rule and check.
struct LocationPickerPostalCode {
    let title: Text
    let label: Text
    let text: Binding<String>
    let actionTitle: Text
    let validate: (String) -> ValidationMessage?
    let check: @MainActor (String) async throws -> CheckedField.Outcome
}
