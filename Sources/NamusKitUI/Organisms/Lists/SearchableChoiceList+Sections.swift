import NamusKitCore
import SwiftUI

extension SearchableOption {
    /// No group: the option shows with the others, under no heading.
    var group: FilterFacet.OptionGroup? {
        nil
    }
}

/// One group of the rows a list people search shows: the group its options share, or none, and its rows, in the app's
/// order.
struct SearchableChoiceListSection<Option: SearchableOption>: Identifiable {
    /// The group the rows' options share; nil for options in none.
    let group: FilterFacet.OptionGroup?
    /// The rows, never none.
    fileprivate(set) var rows: [SearchableChoiceListRow<Option>]

    /// The first row's option identifier, which keys the section and is where the index jumps to.
    var id: String {
        rows[0].id
    }
}

/// One entry of a list's index: the section it jumps to, and its words.
struct SectionIndexEntry: Identifiable, Equatable {
    /// The identifier of the section it jumps to.
    let id: String
    /// Its words, such as "B".
    let title: Text
}

extension SearchableChoiceListLook {
    /// `rows` in their groups, in the app's order: a section starts wherever the group changes from one row to the
    /// next, so options in no group show as one section, as a list without groups does.
    static func sections<Option>(_ rows: [SearchableChoiceListRow<Option>]) -> [SearchableChoiceListSection<Option>] {
        rows.reduce(into: []) { sections, row in
            if let last = sections.indices.last, sections[last].group == row.option.group {
                sections[last].rows.append(row)
            } else {
                sections.append(SearchableChoiceListSection(group: row.option.group, rows: [row]))
            }
        }
    }

    /// The list's index: each of `sections` whose group has an index title, in order; none where fewer than two have
    /// one, since an index of one entry has nowhere else to jump.
    static func index<Option>(_ sections: [SearchableChoiceListSection<Option>]) -> [SectionIndexEntry] {
        let entries = sections.compactMap { section in
            section.group?.indexTitle.map { SectionIndexEntry(id: section.id, title: $0) }
        }
        return entries.count > 1 ? entries : []
    }

    /// How far in from its card's edge a group's heading sits, so its words line up with the rows' marks: the rows'
    /// padding, `rowPadding`, less the room a ``SectionHeader`` keeps around its words.
    static func headingInset(rowPadding: CGFloat, in theme: ResolvedTheme) -> CGFloat {
        max(rowPadding - theme.spacing.xxSmall, 0)
    }
}

extension SearchableChoiceListEvents {
    /// A person jumped through the list's index to the entry at `position` in it.
    func indexJumped(position: Int) {
        log.debug("indexJumped position=\(position)")
    }
}

/// The part of a list people search that scrolls: the rows a search found, each group of them under its heading on a
/// card of its own, then "No results" where nothing was found; and, where two or more groups have an index title,
/// the ``SectionIndex`` at the trailing edge, which jumps to a group.
///
/// VoiceOver reads each heading as a heading, so its rotor jumps from group to group too.
struct SearchableChoiceListSections<Option: SearchableOption, Row: View>: View {
    /// The rows a search found, in the app's order.
    let rows: [SearchableChoiceListRow<Option>]
    /// Whether the list says nothing was found.
    let findsNothing: Bool
    /// The space between one group and the next, and before "No results".
    let spacing: CGFloat
    /// The space around each row's content, which a heading lines up with.
    let rowPadding: CGFloat
    /// A jump through the index, to the entry at that place in it.
    let jumped: (Int) -> Void
    /// Draws a row.
    @ViewBuilder let row: (SearchableChoiceListRow<Option>) -> Row

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let sections = SearchableChoiceListLook.sections(rows)
        let index = SearchableChoiceListLook.index(sections)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: spacing) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                            if let group = section.group {
                                SectionHeader(group.title)
                                    .padding(
                                        .horizontal,
                                        SearchableChoiceListLook.headingInset(rowPadding: rowPadding, in: theme)
                                    )
                            }
                            LazyVStack(spacing: 0) {
                                SearchableChoiceListRows(rows: section.rows, content: row)
                            }
                            .surface(.card)
                        }
                    }
                    if findsNothing {
                        EmptyState(KitWords.nothingFound, systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .safeAreaInset(edge: .trailing, spacing: 0) {
                if !index.isEmpty {
                    SectionIndex(index) { position in
                        proxy.scrollTo(index[position].id, anchor: .top)
                        jumped(position)
                    }
                }
            }
        }
    }
}
