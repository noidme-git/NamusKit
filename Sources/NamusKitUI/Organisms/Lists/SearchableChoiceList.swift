import NamusKitCore
import SwiftUI

/// The kit's one list people search and choose from: the title, with how many are chosen of the most that may be and
/// "Clear all"; what the list shows between its title and its search; the search; and a ``ChoiceRow`` for each option
/// the search finds, on the card surface, in the options' groups where they have them, or "No results".
///
/// ``OptionSearchList`` and ``PeoplePicker`` are each one of these, with their own rows, spacing and log category:
/// the search, the rule for choosing, the refusal at the limit with its haptic and announcement, and the entries each
/// writes are this list's.
struct SearchableChoiceList<Option, Events, Accessory: View, Row: View>: View
where Option: SearchableOption, Events: SearchableChoiceListEvents {
    private let title: Text
    private let options: [Option]
    private let selection: OptionSelection<String>
    private let spacing: CGFloat
    private let padding: CGFloat
    private let accessory: Accessory
    private let row: (Option) -> Row

    /// A list titled `title` of `options`, choosing into `selection` and writing as `events` does, with `query` typed
    /// in its search to begin with: `spacing` between its parts and beside each row's mark, `padding` around each
    /// row's content, `accessory` between its title and its search, and `row` drawing each option's content.
    init(
        title: Text,
        options: [Option],
        selection: OptionSelection<String>,
        events: Events.Type,
        query: String,
        spacing: CGFloat,
        padding: CGFloat,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder row: @escaping (Option) -> Row
    ) {
        self.title = title
        self.options = options
        self.selection = selection
        self.spacing = spacing
        self.padding = padding
        self.accessory = accessory()
        self.row = row
        _query = State(initialValue: query)
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var query: String
    @State private var refusals = 0

    var body: some View {
        let chosen = selection.chosen
        let search = SearchQuery(query, locale: locale)
        let rows = SearchableChoiceListLook.rows(options, query: search)
        let findsNothing = SearchableChoiceListLook.findsNothing(rows, query: search)
        VStack(alignment: .leading, spacing: spacing) {
            header(chosen: chosen)
            accessory
            SearchField(Text(KitWords.search), text: $query)
            SearchableChoiceListSections(
                rows: rows,
                findsNothing: findsNothing,
                spacing: spacing,
                rowPadding: padding
            ) { position in
                Events(log: log).indexJumped(position: position)
            } row: { row in
                choiceRow(row, isSelected: chosen.contains(row.option.id))
            }
        }
        .viewAccessibility(SearchableChoiceListLook.accessibility(title: title))
        .haptic(.warning, trigger: refusals)
        .onAppear {
            let events = Events(log: log)
            events.shown(optionCount: options.count)
            if findsNothing {
                events.nothingFound()
            }
        }
        .onChange(of: chosen.count) { _, count in
            Events(log: log).chosenCount(count)
        }
        .onChange(of: findsNothing) { _, findsNothing in
            if findsNothing {
                Events(log: log).nothingFound()
            }
        }
    }

    /// The title, with how many are chosen of the most that may be, and "Clear all" while several are chosen: side by
    /// side, or stacked at accessibility text sizes, as every such header is.
    private func header(chosen: Set<String>) -> some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: spacing,
            stackedSpacing: theme.spacing.xxSmall
        )
        return layout {
            title
                .textRole(.label)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .viewAccessibility(.hidden)
            if let limit = selection.limit {
                SearchableChoiceListLook.count(chosen.count, of: limit)
                    .monospacedDigit()
                    .textRole(.secondary)
            }
            if SearchableChoiceListLook.showsClearAll(selection) {
                Button {
                    SearchableChoiceListLook.clearAll(selection, events: Events(log: log))
                } label: {
                    Text(KitWords.clearAll)
                }
                .buttonStyle(TextButtonStyle())
            }
        }
        .textMarkRoom([.top, .horizontal])
    }

    /// The row for `row`'s option: its content, its mark, and why it can't be chosen, choosing it by the list's rule,
    /// or refusing past the limit with a haptic and an announcement.
    private func choiceRow(_ row: SearchableChoiceListRow<Option>, isSelected: Bool) -> some View {
        let reason = row.option.disabledReason
        return ChoiceRow(
            isSelected: isSelected,
            style: selection.allowsMultiple ? .multiple : .single,
            disabledReason: reason,
            isTakingTaps: ChoiceRowLook.isTakingTaps(
                isEnabled: reason == nil,
                isSelected: isSelected,
                allowsMultiple: selection.allowsMultiple
            ),
            index: row.index,
            padding: padding,
            spacing: spacing
        ) {
            let outcome = SearchableChoiceListLook.toggle(
                row.option.id,
                at: row.index,
                selection: selection,
                options: options,
                events: Events(log: log)
            )
            if case .refused = outcome {
                refusals += 1
            }
            outcome.announce(in: locale, through: announcer)
        } content: {
            self.row(row.option)
        }
    }
}

/// The rows a search found, for a lazy stack: each option one view, its row with the separator above it but the
/// first's, so the stack keys each option's view by its id alone and builds only the rows on screen.
struct SearchableChoiceListRows<Option: SearchableOption, Content: View>: View {
    /// The rows, in the order they show.
    let rows: [SearchableChoiceListRow<Option>]
    /// Draws a row's content.
    @ViewBuilder let content: (SearchableChoiceListRow<Option>) -> Content

    var body: some View {
        ForEach(Array(rows.enumerated()), id: \.element.id) { position, row in
            VStack(spacing: 0) {
                if position > 0 {
                    Separator()
                }
                content(row)
            }
        }
    }
}
