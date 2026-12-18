import NamusKitCore
import SwiftUI

/// Who a list of people shows as chosen, and what the button that takes one out is called and does.
enum PeoplePickerLook {
    /// The symbol on the button that takes a chosen person out: an X.
    static let removeSymbol = "xmark"

    /// Those chosen, in the app's order whatever order they were chosen in, each with their place among the app's
    /// people, by which the list writes them.
    static func chosen(
        _ people: [PeoplePicker.Person],
        in selection: OptionSelection<String>
    ) -> [SearchableChoiceListRow<PeoplePicker.Person>] {
        let chosen = selection.chosen
        return people.enumerated().compactMap { index, person in
            chosen.contains(person.id) ? SearchableChoiceListRow(index: index, option: person) : nil
        }
    }

    /// What the button on a chosen person does: takes the person `id`, at `index` among the app's `people`, out of
    /// those chosen, and writes it to `events`; nothing where they weren't chosen.
    static func remove(
        _ id: String,
        at index: Int,
        selection: OptionSelection<String>,
        people: [PeoplePicker.Person],
        events: PeoplePickerEvents
    ) {
        guard selection.set(id, isOn: false, options: people) == .changed else { return }
        events.removed(index: index)
    }

    /// The button on a chosen person's face that takes them out: the kit's icon button, named "Remove" and their name,
    /// so VoiceOver and Voice Control tell one from another, on the theme's floating surface over the face.
    @MainActor
    static func removeButton(name: String, action: @escaping () -> Void) -> IconButton {
        IconButton(
            title: KitWords.remove(Text(verbatim: name)),
            systemImage: removeSymbol,
            style: .floating,
            role: nil,
            action: action
        )
    }
}

/// What a list of people to choose from writes to the log, under "ui.people-picker": what every list people search
/// writes, and each person taken out with the button on their face, by their place among the app's people. Never a
/// name, an identifier, or what was typed.
struct PeoplePickerEvents: SearchableChoiceListEvents {
    /// The category its entries carry.
    static let category = "ui.people-picker"

    /// The log its entries go to, under the list's category.
    let log: Log

    /// Events written to `log`, under the list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person took the one at `index` among the app's people out of those chosen, with the button on their face.
    func removed(index: Int) {
        log.info("removed index=\(index)")
    }
}

/// A list of people's spacing where it's drawn: its tokens over the theme's.
struct PeoplePickerMetrics: Hashable {
    /// The space between the list's parts, between the faces of those chosen, and beside each row's mark.
    let spacing: CGFloat
    /// The space around each row's content, inside the card.
    let padding: CGFloat

    /// The metrics of a list with `tokens` in `theme`.
    init(_ tokens: PeoplePickerTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
    }
}
