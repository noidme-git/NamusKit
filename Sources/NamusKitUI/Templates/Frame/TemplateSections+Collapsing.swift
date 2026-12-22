import SwiftUI

extension ContainerValues {
    /// Whether one of a template's sections shows its rows, where the app made it collapsible; nil for a section that
    /// always shows them.
    @Entry var sectionExpansion: Binding<Bool>?
}

extension View {
    /// Makes this section of a template collapsible: its header becomes a row that opens and closes it, and its rows
    /// and footer show only while `isExpanded` is true.
    ///
    /// ```swift
    /// @SceneStorage("settings.showsAdvanced") private var showsAdvanced = false
    ///
    /// SettingsTemplate {
    ///     Section { … } header: { Text("Account") }
    ///     Section {
    ///         Toggle(isOn: $settings.developerMode) { ListRow("Developer mode") }
    ///     } header: {
    ///         Text("Advanced")
    ///     }
    ///     .collapsibleSection(isExpanded: $showsAdvanced)
    /// }
    /// ```
    ///
    /// The header is drawn as a ``DisclosureRow`` is, in ``DisclosureRowStyle``: its words with a chevron after them,
    /// one button that opens and closes the section, at the same margins as the other sections' headers and with no
    /// line under it. The section starts as the app's binding stands, so a section that starts closed passes false,
    /// and the app keeps what people chose, such as in scene storage. VoiceOver reads the header as a heading and a
    /// button, then "Expanded" or "Collapsed"; opening it moves VoiceOver into the rows. The header writes its own
    /// opening and closing under "ui.disclosure-row"; ``SettingsTemplate`` also writes each section opened or closed,
    /// by its place, under its own category, and the other templates write nothing more.
    ///
    /// While people search a ``SettingsTemplate``, each section shows the rows the app found in it, open or closed,
    /// under its header as any section's: so a search finds a setting in a closed section. The app's binding stays as
    /// it was, so the section is as people left it once the search ends.
    ///
    /// A section with no header can't collapse, as nothing would name it: its rows show as any section's do. Outside a
    /// template that draws the app's sections, such as ``SettingsTemplate``, it changes nothing.
    ///
    /// - Parameter isExpanded: Whether the section's rows show, which the header's button turns over.
    /// - Made of: a value the templates read from the app's sections.
    /// - Used by: an app's sections of settings people rarely change.
    public func collapsibleSection(isExpanded: Binding<Bool>) -> some View {
        containerValue(\.sectionExpansion, isExpanded)
    }
}

extension TemplateSectionsLook {
    /// Whether a section collapses: where the app made it collapsible with `expansion` and it has a header to name it.
    static func collapses(expansion: Binding<Bool>?, hasHeader: Bool) -> Bool {
        expansion != nil && hasHeader
    }

    /// The app's `expansion` of the section at `section`, telling `report` each time it opens or closes, before the
    /// app's binding takes it; set to what it already is, it tells nothing.
    @MainActor
    static func expansion(_ expansion: Binding<Bool>, section: Int, report: TemplateSectionReport) -> Binding<Bool> {
        let toggled = report.sectionToggled
        return Binding { @MainActor in
            expansion.wrappedValue
        } set: { @MainActor isExpanded in
            if isExpanded != expansion.wrappedValue {
                toggled?(section, isExpanded)
            }
            expansion.wrappedValue = isExpanded
        }
    }
}
