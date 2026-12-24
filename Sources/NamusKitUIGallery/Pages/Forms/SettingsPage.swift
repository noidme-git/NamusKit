import NamusKitUI
import SwiftUI

/// The app's settings: the person's own row, which opens their profile, then privacy, notifications, the theme,
/// storage and data, and the app's version, with a search that finds a setting by its name or what it's about.
///
/// It fills the settings template: each row a ``ListRow`` after an ``IconTile``, with a switch, or the value chosen
/// from a menu; the ``ThemePicker`` for the look; and a ``Footnote`` under the sections that need one, privacy's with
/// the rest a tap away. The page filters as people type, and the notes step aside while they search. The choice of
/// theme is kept as the person's setting; the page doesn't redraw itself in it.
struct SettingsPage: View {
    @State private var settings: SettingsChoices
    @Environment(\.locale) private var locale

    /// The person whose settings these are: the profile the header opens.
    private let profile = ProfileDraft.Fields()

    /// The settings in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: SettingsState) {
        _settings = State(initialValue: SettingsChoices(state))
    }

    var body: some View {
        SettingsTemplate(
            searchText: $settings.query,
            prompt: Text(verbatim: "Search settings"),
            phase: settings.phase
        ) {
            ForEach(settings.sections(locale: locale)) { group in
                Section {
                    ForEach(group.rows) { row in
                        SettingsRowContent(row: row, settings: $settings)
                    }
                } header: {
                    Text(verbatim: group.section.title)
                } footer: {
                    if settings.showsFootnotes, let footnote = group.section.footnote {
                        Footnote(footnote.text, learnMore: footnote.learnMore.map { Text(verbatim: $0) })
                    }
                }
            }
        } header: {
            NavigationLink {
                ProfileEditPage(state: .editing)
            } label: {
                ListRow(profile.name, subtitle: Text(verbatim: profile.work)) {
                    Avatar(profile.name, colorSeed: SamplePeople.viewerID, size: .large)
                        .photo(SamplePeople.ownPhoto)
                } trailing: {
                    Icon(systemImage: "chevron.forward")
                }
            }
        } empty: {
            EmptyState(
                Text(verbatim: "No settings found"),
                systemImage: "magnifyingglass",
                description: Text(verbatim: "Check the spelling, or try fewer words.")
            )
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your settings"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                settings.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Settings"))
    }
}

/// One setting's row: a switch, a value chosen from a menu, the theme picker, or the app's version.
private struct SettingsRowContent: View {
    let row: SettingsRow
    @Binding var settings: SettingsChoices

    var body: some View {
        switch row {
        case .lastSeen:
            SettingsChoiceRow(row: row, choice: $settings.lastSeen)
        case .profilePhoto:
            SettingsChoiceRow(row: row, choice: $settings.profilePhoto)
        case .readReceipts:
            SettingsSwitchRow(row: row, isOn: $settings.sendsReadReceipts)
        case .messageAlerts:
            SettingsSwitchRow(row: row, isOn: $settings.alertsForMessages)
        case .groupAlerts:
            SettingsSwitchRow(row: row, isOn: $settings.alertsForGroups)
        case .previews:
            SettingsSwitchRow(row: row, isOn: $settings.showsPreviews)
        case .theme:
            ThemePicker(selection: $settings.family, appearance: $settings.appearance)
        case .mediaDownload:
            SettingsChoiceRow(row: row, choice: $settings.mediaDownload)
        case .lessDataForCalls:
            SettingsSwitchRow(row: row, isOn: $settings.usesLessDataForCalls)
        case .version:
            ListRow(row.title) {
                SettingsRowTile(row: row)
            } trailing: {
                Text(verbatim: "1.0").textRole(.secondary)
            }
        }
    }
}

/// A setting turned on and off: its row, with a switch at the end.
private struct SettingsSwitchRow: View {
    let row: SettingsRow
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            ListRow(row.title) {
                SettingsRowTile(row: row)
            }
        }
        .toggleStyle(.switch)
    }
}

/// A setting with a few values: its row, the value chosen at the end, opening a menu of the values.
private struct SettingsChoiceRow<Choice: SettingsChoice>: View {
    let row: SettingsRow
    @Binding var choice: Choice

    var body: some View {
        Menu {
            Picker(selection: $choice) {
                ForEach(Choice.allCases, id: \.self) { option in
                    Text(verbatim: option.title).tag(option)
                }
            } label: {
                Text(verbatim: row.title)
            }
            .pickerStyle(.inline)
        } label: {
            ListRow(row.title) {
                SettingsRowTile(row: row)
            } trailing: {
                Text(verbatim: choice.title).textRole(.secondary)
            }
        }
        .menuStyle(.button)
    }
}

/// The tile before a setting's name: its symbol on its section's tone.
private struct SettingsRowTile: View {
    let row: SettingsRow

    var body: some View {
        IconTile(Icon(systemImage: row.systemImage), fill: row.tone)
    }
}

#Preview("Settings") {
    PagePreview(.settings) { (state: SettingsState) in
        SettingsPage(state: state)
    }
}
