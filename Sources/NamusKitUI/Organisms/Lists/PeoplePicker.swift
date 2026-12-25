import NamusKitCore
import SwiftUI

/// A list people search to choose others from, such as who a message is forwarded to, who joins a new group or a call,
/// who sees an update, or who a safety alert goes to: any number of them, up to a limit where the app sets one.
///
/// The app passes its people as ``PeoplePicker/Person``s, each with a name, and a line about them, a photo and other
/// words they're found by where it has them. The list keeps what's typed in its search and shows, in the app's order,
/// the people whose words hold every word typed, whatever their case or accents: their name, which always finds them,
/// and any others the app gives, such as a nickname or the name in another script. Where a search finds no one, the
/// list says so.
///
/// Those chosen show above the search, in the app's order, each a face with a button that takes them out again, so a
/// person sees who's chosen while they search for others. A tap on a row chooses or clears its person, and "Clear All"
/// clears everyone. A `limit` caps how many: past it a tap is refused with the theme's warning haptic and an
/// announcement, "You can choose up to 5", and "3 of 5" shows beside the title. Someone the app says can't be chosen,
/// such as a person already in the group, is dimmed and says why in the app's words; once chosen, they can still be
/// taken out.
///
/// ```swift
/// PeoplePicker("Forward to", people: contacts.map { contact in
///     PeoplePicker.Person(id: contact.id, name: contact.name, photo: contact.photo)
/// }, selection: $recipients, limit: 5)
/// ```
///
/// It fills the space it's given, such as a sheet: the title, those chosen and the search stay at its top while the
/// rows scroll under them, or, at accessibility text sizes, scroll with them, so large words never take the screen;
/// every part starts at the leading edge, so it mirrors in right-to-left languages. The sheet's buttons, such as Send
/// or Next, are the app's.
///
/// - States: no one, some or as many as the limit chosen; searching; no one found; people who can't be chosen.
/// - Interactions: typing in the search; a tap on a row chooses or clears its person; the button on a chosen face
///   takes them out; "Clear All".
///
/// VoiceOver reads the list as a container named by its title, with how many are chosen, such as "3 chosen", where
/// there's no limit, then the count and "Clear All", a button for each person chosen, named "Remove" and their name,
/// the search, and each row as one button, the name, the line about them and why they can't be chosen, heard as
/// selected while they're chosen. The chosen faces and their names aren't read, as their buttons name them. Each row
/// shows the theme's focus ring under a keyboard and takes taps across its whole width, at least the theme's row
/// height tall. Its spacing comes from ``PeoplePickerTokens``.
///
/// It writes to the log under "ui.people-picker": at notice how many people it has as it appears; at info each person
/// chosen or cleared in the rows and each taken out with the button on their face, by their place among the app's
/// people, and "Clear All", with how many it cleared; at warning a tap refused at the limit, and how many people no
/// search can find, those with an empty name and no other words, as it appears and as that changes, where any; at
/// debug how many are chosen whenever that changes, and a search that finds no one. Never a name, an identifier, or
/// what was typed. Its search field writes its own under "ui.search-field", and its faces' photos theirs under
/// "ui.loaded-image".
///
/// Don't use it to choose among things that aren't people, such as languages: that's an ``OptionSearchList``, which
/// searches and chooses the same way.
///
/// - Made of: the kit's one list people search, as ``OptionSearchList`` is: a ``SearchField``; a ``ChoiceRow`` for each
///   person shown, holding a ``ListRow`` with an ``Avatar`` and its `photo(_:)`, between ``Separator``s on the card
///   `surface(_:)`; an ``EmptyState`` where no one is found; above them the title and the count in text roles and
///   "Clear All" in the ``TextButtonStyle``; and those chosen, each an ``Avatar`` with an ``IconButton`` on it.
/// - Used by: an app's sheets that choose people: forwarding, a new group, adding people to a call, who sees an update,
///   safety contacts, sharing a list.
public struct PeoplePicker: View {
    private let title: Text
    private let people: [Person]
    private let selection: OptionSelection<String>
    private let query: String

    /// Creates a list of people to choose from, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What they're chosen for, such as "Forward to" or "Add members".
    ///   - people: The app's people, in order, such as those talked to most first.
    ///   - selection: The identifiers of the people chosen.
    ///   - limit: How many may be chosen at most; nil, the default, for any number.
    public init(
        _ titleKey: LocalizedStringKey,
        people: [Person],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(Text(titleKey), people: people, selection: selection, limit: limit)
    }

    /// Creates a list of people to choose from, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        people: [Person],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(Text(titleResource), people: people, selection: selection, limit: limit)
    }

    /// Creates a list of people to choose from, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        people: [Person],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(Text(title), people: people, selection: selection, limit: limit)
    }

    /// Creates a list of people to choose from, titled by a `Text` you have formatted or styled.
    public init(_ title: Text, people: [Person], selection: Binding<Set<String>>, limit: Int? = nil) {
        self.init(title: title, people: people, selection: selection, limit: limit)
    }

    /// A list titled `title` of `people`, choosing into `selection` up to `limit`, with `query` typed in its search to
    /// begin with.
    init(title: Text, people: [Person], selection: Binding<Set<String>>, limit: Int?, query: String = "") {
        self.title = title
        self.people = people
        self.selection = .multiple(selection, limit: limit)
        self.query = query
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @TextScale(relativeTo: .body) private var textScale

    /// The list.
    public var body: some View {
        let metrics = PeoplePickerMetrics(theme.components.peoplePicker, in: theme)
        SearchableChoiceList(
            title: title,
            options: people,
            selection: selection,
            events: PeoplePickerEvents.self,
            query: query,
            spacing: metrics.spacing,
            padding: metrics.padding
        ) {
            chosenPeople(metrics: metrics)
        } row: { person in
            ListRow(person.name, subtitle: person.detail) {
                Avatar(person.name, colorSeed: person.colorSeed).photo(person.photo)
            }
        }
    }

    /// Those chosen, in the app's order, side by side and scrolling sideways where there are more than fit; nothing
    /// while no one is chosen.
    @ViewBuilder
    private func chosenPeople(metrics: PeoplePickerMetrics) -> some View {
        let chosen = PeoplePickerLook.chosen(people, in: selection)
        if !chosen.isEmpty {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: metrics.spacing) {
                    ForEach(chosen) { row in
                        chosenPerson(row)
                    }
                }
                .textMarkRoom(.vertical)
            }
            .scrollIndicators(.hidden)
        }
    }

    /// One person chosen: their face, with the button that takes them out on its top trailing corner, and their name
    /// under it, on two lines at most, as wide as the face. VoiceOver reads only the button, which names them.
    private func chosenPerson(_ row: SearchableChoiceListRow<Person>) -> some View {
        let person = row.option
        let size = Avatar.Size.large
        return VStack(spacing: theme.spacing.xxSmall) {
            Avatar(person.name, colorSeed: person.colorSeed, size: size)
                .photo(person.photo)
                .viewAccessibility(.hidden)
                .overlay(alignment: .topTrailing) {
                    PeoplePickerLook.removeButton(name: person.name) {
                        PeoplePickerLook.remove(
                            person.id,
                            at: row.index,
                            selection: selection,
                            people: people,
                            events: PeoplePickerEvents(log: log)
                        )
                    }
                    .controlSize(.mini)
                }
            Text(verbatim: person.name)
                .textRole(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: size.diameter(density: theme.density, textScale: textScale))
                .viewAccessibility(.hidden)
        }
    }
}

#Preview("People picker") {
    @Previewable @State var chosen: Set<String> = ["asha", "meera"]
    let people = [
        PeoplePicker.Person(id: "asha", name: "Asha Rao", detail: Text(verbatim: "At the station")),
        PeoplePicker.Person(id: "ravi", name: "Ravi Kumar", otherSearchTerms: ["Chintu"]),
        PeoplePicker.Person(id: "meera", name: "Meera Iyer", detail: Text(verbatim: "Busy")),
        PeoplePicker.Person(id: "dev", name: "Dev Shah", disabledReason: Text(verbatim: "Already in the group"))
    ]
    return ThemesPreview {
        PeoplePicker(Text(verbatim: "Add members"), people: people, selection: $chosen, limit: 3)
            .frame(width: 360, height: 520)
    }
}
