import NamusKitCore
import SwiftUI

extension SearchableOption {
    /// No group: the option shows with the others, under no heading.
    var group: FilterFacet.OptionGroup? {
        nil
    }
}

/// What keys a section of a list people search: the run of options it starts with, by where that run starts among the
/// app's options. A search that keeps any of the run's options keeps the key, and it's never an option's identifier.
struct SearchableChoiceListSectionID: Hashable, Comparable {
    /// Where the run starts among the app's options.
    let run: Int

    /// Whether `lhs` comes before `rhs` in the list: sections come in the order of their runs.
    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.run < rhs.run
    }
}

/// One group of the rows a list people search shows: the group its options share, or none, and its rows, in the app's
/// order.
struct SearchableChoiceListSection<Option: SearchableOption>: Identifiable {
    /// The group the rows' options share; nil for options in none.
    let group: FilterFacet.OptionGroup?
    /// The rows, never none.
    fileprivate(set) var rows: [SearchableChoiceListRow<Option>]

    /// The run its first row belongs to, which keys the section and is where the index jumps to: a run's rows are
    /// next to each other, so they always share a section, and no two sections start with one run.
    var id: SearchableChoiceListSectionID {
        SearchableChoiceListSectionID(run: rows[0].run)
    }
}

/// One entry of a list's index: the section it jumps to, and its words.
struct SectionIndexEntry: Identifiable, Equatable {
    /// The section it jumps to.
    let id: SearchableChoiceListSectionID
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

    /// The entry of `index` the list is at while `section` is the topmost section showing: the last entry at or
    /// before it, so a section with no index title is at the one above it; the first where it's above every entry, or
    /// none shows. So the index follows the list as a person scrolls it, and as a search changes its sections.
    static func entry(in index: [SectionIndexEntry], at section: SearchableChoiceListSectionID?) -> Int {
        guard let section else { return 0 }
        return index.lastIndex { $0.id <= section } ?? 0
    }

    /// How much of a section must show for it to count as on screen: any of it, so a tall section whose top has
    /// scrolled away is still the one at the top.
    static let showingShare = 0.01

    /// Whether a scroll in `phase` is a person's own, a drag or the fling after it: what ends the index's stay at the
    /// section a person jumped to.
    static func isPersonScrolling(_ phase: ScrollPhase) -> Bool {
        switch phase {
        case .tracking, .interacting, .decelerating: true
        case .idle, .animating: false
        @unknown default: false
        }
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

/// The part of a list people search that scrolls: what the list puts over the rows to scroll with them, the rows a
/// search found, each group of them under its heading on a card of its own, then "No results" where nothing was found;
/// and, where two or more groups have an index title, the ``SectionIndex`` at the trailing edge, which jumps to a group
/// and is at the group topmost on screen.
///
/// VoiceOver reads each heading as a heading, so its rotor jumps from group to group too.
struct SearchableChoiceListSections<Option: SearchableOption, Top: View, Row: View>: View {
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
    /// What scrolls over the rows, where the list puts anything there.
    @ViewBuilder let top: Top
    /// Draws a row.
    @ViewBuilder let row: (SearchableChoiceListRow<Option>) -> Row

    @Environment(\.resolvedTheme) private var theme
    /// The section topmost on screen, as the scroll reports it.
    @State private var topSection: SearchableChoiceListSectionID?
    /// The section a person last jumped to through the index, which the index stays at until they scroll by hand or
    /// the sections change: so it says where they jumped, even where the list can't scroll that far.
    @State private var jumpedSection: SearchableChoiceListSectionID?

    var body: some View {
        let sections = SearchableChoiceListLook.sections(rows)
        let index = SearchableChoiceListLook.index(sections)
        ScrollViewReader { proxy in
            scroll(sections: sections)
                .onScrollTargetVisibilityChange(
                    idType: SearchableChoiceListSectionID.self,
                    threshold: SearchableChoiceListLook.showingShare
                ) { showing in
                    topSection = showing.min()
                }
                .onScrollPhaseChange { _, phase in
                    if SearchableChoiceListLook.isPersonScrolling(phase) {
                        jumpedSection = nil
                    }
                }
                .onChange(of: index.map(\.id)) {
                    jumpedSection = nil
                }
                .safeAreaInset(edge: .trailing, spacing: 0) {
                    if !index.isEmpty {
                        SectionIndex(
                            index,
                            current: SearchableChoiceListLook.entry(in: index, at: jumpedSection ?? topSection)
                        ) { position in
                            jumpedSection = index[position].id
                            proxy.scrollTo(index[position].id, anchor: .top)
                            jumped(position)
                        }
                    }
                }
        }
    }

    /// What the list puts over the rows, then the sections, each under its heading on a card of its own, then "No
    /// results" where nothing was found. Only the sections are built lazily: a lazy stack sized at its ideal width by
    /// its first part, the short title over the rows, left the rows no room for their words.
    private func scroll(sections: [SearchableChoiceListSection<Option>]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                top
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
                .scrollTargetLayout()
            }
        }
    }
}
