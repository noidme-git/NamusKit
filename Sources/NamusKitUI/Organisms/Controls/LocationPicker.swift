import NamusKitCore
import SwiftUI

/// Where something goes, chosen one of three ways: a saved address, the person's current location, or a postal code,
/// such as where an order is delivered, where a service comes to, or the area a list of places is for.
///
/// Each way is a section under the app's heading, in that order. The saved addresses are ``AddressCard``s in a
/// ``ChoiceGroup``, one chosen at a time; with none saved, the section is left out. The current location, where the app
/// adds it with ``currentLocation(_:actionTitle:status:isLocating:locate:openSettings:)``, is the app's button, such
/// as "Use my current location", which shows a spinner while the app locates. Once the person has said no, the section
/// says so in the permission screen's words, with Open Settings, the one place the answer changes; where the device
/// doesn't allow it at all, it says so and offers nothing. The postal code, where the app adds it with
/// ``postalCode(_:label:text:actionTitle:validate:check:)``, is a ``CheckedField``: the app checks the code it's given
/// and answers with its line, such as the city, or its reason, such as a code it doesn't serve. Finding the location,
/// what a code covers and where the app serves are the app's: the picker shows each state. Show it in a
/// ``SheetTemplate``, which gives it the sheet's surface, a title and Close.
///
/// ```swift
/// SheetTemplate("Choose a location") {
///     LocationPicker("Saved addresses", addresses: addresses, selection: $addressID)
///         .currentLocation(
///             Text("Current location"),
///             actionTitle: Text("Use my current location"),
///             status: locationStatus,
///             isLocating: isLocating,
///             locate: locate,
///             openSettings: openSettings
///         )
///         .postalCode(Text("Or enter a PIN code"), label: Text("PIN code"), text: $code, actionTitle: Text("Check")) {
///             code in try await areas.check(code)
///         }
/// }
/// ```
///
/// - States: addresses saved or none; an address chosen, or one the app can't serve, with its reason; locating; the
///   location turned off, or not allowed on the device; a code typed, checking, accepted with the app's line, or
///   refused with its reason.
/// - Interactions: choose an address; locate; Open Settings; type a code and check it.
///
/// VoiceOver reads the sections in order, each heading as a heading: the addresses as a group named by their heading,
/// each one button, the chosen one selected; the app's locate button, "In progress" while it locates, or what the
/// section says of the location and Open Settings; then the code's field, its button and its answer. Every part
/// starts at the leading edge, so it mirrors in right-to-left languages, and wraps or stacks at the largest text
/// sizes, as its parts do. Its spacing comes from the theme, at its density.
///
/// It writes to the log under "ui.location-picker": at info the address a person chooses, by its place, a tap on the
/// locate button, Open Settings, and each code's check as it ends, by whether the app accepted it; at warning the
/// location shown turned off, with its status. Never an address, a code, a place or the app's words. Its choice
/// group, its field and its headings write their own.
///
/// Don't use it to type a whole address: that's the app's address form. Don't use it to show a place on a map: the
/// map is the app's.
///
/// - Made of: a ``SectionHeader`` over each section; a ``ChoiceGroup`` of ``AddressCard``s; the app's button in the
///   ``SecondaryButtonStyle`` with `buttonLoading(_:)`, or a ``Footnote`` and Open Settings in the
///   ``TextButtonStyle``; a ``CheckedField``.
/// - Used by: an app's checkout, its delivery and service areas, and its location sheets.
public struct LocationPicker: View {
    private let title: Text
    private let addresses: [PostalAddress]
    private let selection: Binding<PostalAddress.ID?>
    private let disabledReason: (PostalAddress) -> Text?
    private var location: LocationPickerLocation?
    private var postal: LocationPickerPostalCode?

    /// Creates a location picker whose saved addresses are headed by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The saved addresses' heading, such as "Saved addresses".
    ///   - addresses: The person's saved addresses, in order; none leaves their section out.
    ///   - selection: The chosen address's identifier; nil for none.
    ///   - disabledReason: Why an address can't be chosen, such as one the app doesn't serve; nil, the default for
    ///     every address, where it can be.
    public init(
        _ titleKey: LocalizedStringKey,
        addresses: [PostalAddress],
        selection: Binding<PostalAddress.ID?>,
        disabledReason: @escaping (PostalAddress) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleKey), addresses: addresses, selection: selection, disabledReason: disabledReason)
    }

    /// Creates a location picker whose saved addresses are headed by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        addresses: [PostalAddress],
        selection: Binding<PostalAddress.ID?>,
        disabledReason: @escaping (PostalAddress) -> Text? = { _ in nil }
    ) {
        self.init(Text(titleResource), addresses: addresses, selection: selection, disabledReason: disabledReason)
    }

    /// Creates a location picker whose saved addresses are headed by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        addresses: [PostalAddress],
        selection: Binding<PostalAddress.ID?>,
        disabledReason: @escaping (PostalAddress) -> Text? = { _ in nil }
    ) {
        self.init(Text(title), addresses: addresses, selection: selection, disabledReason: disabledReason)
    }

    /// Creates a location picker whose saved addresses are headed by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        addresses: [PostalAddress],
        selection: Binding<PostalAddress.ID?>,
        disabledReason: @escaping (PostalAddress) -> Text? = { _ in nil }
    ) {
        self.title = title
        self.addresses = addresses
        self.selection = selection
        self.disabledReason = disabledReason
    }

    /// This picker with a section for the person's current location after the saved addresses: the app's button,
    /// which shows a spinner and takes no taps while the app locates, or, once the person has said no, the permission
    /// screen's words with Open Settings.
    ///
    /// - Parameters:
    ///   - title: The section's heading, such as "Current location".
    ///   - actionTitle: The button's words, such as "Use my current location".
    ///   - status: What the person allowed, as the app last read it from the system. Before they're asked, the button
    ///     shows: the app's `locate` asks the system.
    ///   - isLocating: Whether the app is finding the location now.
    ///   - locate: What the button does: find the location, asking the system first where it hasn't asked.
    ///   - openSettings: What Open Settings does: open the app's page in the Settings app.
    public func currentLocation( // swiftlint:disable:this function_parameter_count - as PermissionPrompt's
        _ title: Text,
        actionTitle: Text,
        status: PermissionStatus,
        isLocating: Bool,
        locate: @escaping () -> Void,
        openSettings: @escaping () -> Void
    ) -> LocationPicker {
        var picker = self
        picker.location = LocationPickerLocation(
            title: title,
            actionTitle: actionTitle,
            status: status,
            isLocating: isLocating,
            locate: locate,
            openSettings: openSettings
        )
        return picker
    }

    /// This picker with a section for a postal code last: a ``CheckedField`` whose `check` answers whether the app
    /// serves the code, with its line, such as the city, or its reason.
    ///
    /// - Parameters:
    ///   - title: The section's heading, such as "Or enter a PIN code".
    ///   - label: The field's name, shown as its prompt and read by VoiceOver, such as "PIN code".
    ///   - text: The code typed.
    ///   - actionTitle: The app's word for its check, such as "Check".
    ///   - validate: The app's rule for a code, less spaces at either end, before any check: the message for one it
    ///     refuses, or nil for one it takes. Every code by default.
    ///   - check: Checks the code, less spaces at either end, and gives the app's answer; it throws where it can't
    ///     check, as when the network fails.
    public func postalCode(
        _ title: Text,
        label: Text,
        text: Binding<String>,
        actionTitle: Text,
        validate: @escaping (String) -> ValidationMessage? = { _ in nil },
        check: @escaping @MainActor (String) async throws -> CheckedField.Outcome
    ) -> LocationPicker {
        var picker = self
        picker.postal = LocationPickerPostalCode(
            title: title,
            label: label,
            text: text,
            actionTitle: actionTitle,
            validate: validate,
            check: check
        )
        return picker
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The picker.
    public var body: some View {
        let events = LocationPickerEvents(log: log)
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            if !addresses.isEmpty {
                LocationPickerSection(title) {
                    ChoiceGroup(
                        title: title,
                        options: addresses,
                        selection: .single(Binding {
                            selection.wrappedValue
                        } set: { id in
                            LocationPickerLook.choose(id, in: addresses, selection: selection, events: events)
                        }),
                        row: { address in AddressCard(address) },
                        disabledReason: disabledReason,
                        showsTitle: false
                    )
                }
            }
            if let location {
                LocationPickerSection(location.title) {
                    LocationPickerLocate(location: location, events: events)
                }
            }
            if let postal {
                LocationPickerSection(postal.title) {
                    CheckedField(
                        postal.label,
                        text: postal.text,
                        actionTitle: postal.actionTitle,
                        validate: postal.validate
                    ) { code in
                        try await LocationPickerLook.check(code, events: events, check: postal.check)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One of a location picker's sections: the app's heading, read as a heading, over its content.
private struct LocationPickerSection<Content: View>: View {
    let title: Text
    let content: Content

    init(_ title: Text, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            SectionHeader(title)
            content
        }
    }
}

/// A location picker's current location: the app's button, a spinner on it while the app locates; or, turned off, the
/// permission screen's words, with Open Settings where the person can change it. A location shown turned off is
/// written as it shows and as the status changes to it.
private struct LocationPickerLocate: View {
    let location: LocationPickerLocation
    let events: LocationPickerEvents

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch LocationPickerLook.location(for: location.status) {
            case .locate:
                Button {
                    locate()
                } label: {
                    Label {
                        location.actionTitle
                    } icon: {
                        Icon(systemImage: LocationPickerLook.locateSymbol, coloring: .inherited)
                    }
                }
                .buttonStyle(.secondary)
                .buttonLoading(location.isLocating)
                .viewAccessibility(LocationPickerLook.locateAccessibility) { (_: LocationPickerLook.Action) in
                    locate()
                }
            case .turnedOff(let offersSettings):
                VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                    if let words = LocationPickerLook.turnedOffWords(location.status) {
                        Footnote(words)
                    }
                    if offersSettings {
                        Button {
                            LocationPickerLook.openSettings(events: events, openSettings: location.openSettings)
                        } label: {
                            Text(LocationPickerLook.settingsWords)
                        }
                        .buttonStyle(TextButtonStyle())
                        .viewAccessibility(LocationPickerLook.settingsAccessibility) { (_: LocationPickerLook.Action) in
                            LocationPickerLook.openSettings(events: events, openSettings: location.openSettings)
                        }
                    }
                }
            }
        }
        .onChange(of: location.status, initial: true) { _, status in
            LocationPickerLook.locationShown(status, events: events)
        }
    }

    /// The locate button's one action, for a tap and for an activation alike: nothing while the app locates.
    private func locate() {
        LocationPickerLook.locate(isLocating: location.isLocating, events: events, locate: location.locate)
    }
}

#Preview("Location picker") {
    @Previewable @State var chosen: PostalAddress.ID? = "home"
    @Previewable @State var code = ""
    ThemesPreview {
        ScrollView {
            LocationPicker(
                String("Saved addresses"),
                addresses: [
                    PostalAddress(id: "home", label: "Home", lines: ["12 Lake Road"], city: "Bengaluru"),
                    PostalAddress(id: "work", label: "Work", lines: ["4 Hill Street"], city: "Chennai")
                ],
                selection: $chosen
            )
            .currentLocation(
                Text(verbatim: "Current location"),
                actionTitle: Text(verbatim: "Use my current location"),
                status: .denied,
                isLocating: false,
                locate: {},
                openSettings: {}
            )
            .postalCode(
                Text(verbatim: "Postal code"),
                label: Text(verbatim: "PIN code"),
                text: $code,
                actionTitle: Text(verbatim: "Check")
            ) { _ in .accepted(Text(verbatim: "Bengaluru")) }
            .padding()
        }
        .frame(width: 360, height: 640)
    }
}
