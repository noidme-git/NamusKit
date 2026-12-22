import SwiftUI

/// Where a row sits among a template's sections: its section's position and its own within the section, each from 0.
struct TemplateRowPosition: Hashable, Sendable {
    /// The section's position among the app's sections.
    let section: Int
    /// The row's position within its section.
    let index: Int
}

/// How a template draws the app's sections. In both, a section's header reads as a heading, as
/// ``TemplateSectionHeading`` decides.
enum TemplateSectionStyle: Hashable, Sendable {
    /// Each section's rows together on the theme's card surface, with a line between rows, its header above the card
    /// and its footer under it: a page of grouped rows, such as settings, a form or a person's info. Built at once,
    /// as such a page holds few rows.
    case grouped
    /// Each section's header, then its rows on the screen's background, as the app draws them: results under their
    /// headers, such as a search's, or what a detail screen says about its subject. Built as they come near the
    /// screen, so a section of hundreds of results costs only the rows people see.
    case plain
}

/// What a template learns from its sections as people use them. Each is optional: a template asks only for what it
/// writes.
struct TemplateSectionReport {
    /// Called with a row's place when a button or link in it runs, before its own action.
    var rowTapped: (@MainActor (TemplateRowPosition) -> Void)?
    /// Called with a section's position each time any of it comes into view, or it leaves it.
    var sectionVisibility: (@MainActor (_ section: Int, _ isVisible: Bool) -> Void)?
    /// Called with a collapsible section's position and whether it opened, each time a person opens or closes it.
    var sectionToggled: (@MainActor (_ section: Int, _ isExpanded: Bool) -> Void)?

    /// A report that tells `sighted` the position of each section the first time any of it comes into view, and never
    /// again: going out of view, coming back, or the template drawn anew say nothing more. `seen` keeps the sections
    /// sighted, for as long as the template that holds it.
    ///
    /// The one owner of a section's first sighting, which a template writes as its `sectionVisible`.
    @MainActor
    static func firstSightings(
        seen: Binding<Set<Int>>,
        sighted: @escaping @MainActor (_ section: Int) -> Void
    ) -> TemplateSectionReport {
        TemplateSectionReport(sectionVisibility: { section, isVisible in
            guard isVisible, seen.wrappedValue.insert(section).inserted else { return }
            sighted(section)
        })
    }
}

/// The app's sections, one under another, in the template's style: the one owner of how the templates read and draw
/// a section in a scrolling column, so a contact's info, settings, a form, a search's results and a detail screen look
/// and behave alike.
///
/// The template hands over the app's `Section`s as the app gave them; rows outside a section form one of their own.
/// Each header reads as a heading, as ``TemplateSectionHeading`` decides. A section the app made collapsible, with
/// `collapsibleSection(isExpanded:)`, and gave a header, has that header drawn as a disclosure row that opens and
/// closes it, in ``DisclosureRowStyle`` at the sections' inner margin and with no line under it, as the other sections
/// have none; and its rows and footer under it while it's open. Where the template says sections don't collapse, as
/// while people search its rows, each is drawn as a section that always shows its rows, and the app's binding is left
/// as it was. Each row is drawn as the app
/// made it, at the full width, and a button or link in it draws as the row itself: its label's own look, the whole row
/// taking taps, dimmed while pressed, with the theme's focus ring. A plain label takes the accent, or the danger tone
/// for a destructive button, as the kit's other buttons do; a ``ListRow`` keeps its own colours. A button that the app
/// gives a style of its own keeps it, and isn't reported; so does a button in a header or a footer. Plain sections and
/// their rows are built as they come near the screen; grouped ones at once.
///
/// It reads the sections twice, with `Group(sections:)`: once as the app made them, for the headers and footers, and
/// once with ``TemplateRowButtonStyle`` given to every button in them, for the rows. SwiftUI draws a section's views
/// in the environment where the sections were read, so a style given to a row once read has no effect on it.
///
/// Pure layout: it writes nothing to the log itself. The template that draws it writes what the report tells it.
struct TemplateSectionList<Sections: View>: View {
    let sections: Sections
    let style: TemplateSectionStyle
    var report = TemplateSectionReport()
    /// Whether a section the app made collapsible collapses: false while every row the app gives must show, as while
    /// people search.
    var sectionsCollapse = true

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Group(sections: sections) { asMade in
            Group(sections: sections.buttonStyle(TemplateRowButtonStyle())) { withRowButtons in
                TemplateStack(isLazy: style == .plain, spacing: theme.spacing.large) {
                    ForEach(withRowButtons.enumerated(), id: \.element.id) { index, section in
                        let made = asMade[asMade.startIndex + index]
                        TemplateSection(
                            header: made.header,
                            rows: section.content,
                            footer: made.footer,
                            expansion: sectionsCollapse ? made.containerValues.sectionExpansion : nil,
                            index: index,
                            style: style,
                            report: report
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// A column of views at the leading edge: built as they come near the screen where it `isLazy`, or all at once.
private struct TemplateStack<Content: View>: View {
    let isLazy: Bool
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        if isLazy {
            LazyVStack(alignment: .leading, spacing: spacing) {
                content
            }
        } else {
            VStack(alignment: .leading, spacing: spacing) {
                content
            }
        }
    }
}

/// One section: its header, its rows, then its footer; where it collapses, given an `expansion`, and it has a header,
/// the header a disclosure row, with the rows and the footer under it while it's open.
private struct TemplateSection: View {
    let header: SubviewsCollection
    let rows: SubviewsCollection
    let footer: SubviewsCollection
    let expansion: Binding<Bool>?
    let index: Int
    let style: TemplateSectionStyle
    let report: TemplateSectionReport

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let inset = style == .grouped ? theme.spacing.medium : 0
        Group {
            if let expansion, TemplateSectionsLook.collapses(expansion: expansion, hasHeader: !header.isEmpty) {
                DisclosureGroup(isExpanded: TemplateSectionsLook.expansion(expansion, section: index, report: report)) {
                    VStack(alignment: .leading, spacing: theme.spacing.small) {
                        rowsAndFooter(inset: inset)
                    }
                } label: {
                    TemplateSectionHeading(header: header)
                }
                .disclosureGroupStyle(DisclosureRowStyle(labelInset: inset, showsSeparator: false))
            } else {
                VStack(alignment: .leading, spacing: theme.spacing.small) {
                    if !header.isEmpty {
                        TemplateSectionHeading(header: header)
                            .textRole(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, inset)
                    }
                    rowsAndFooter(inset: inset)
                }
            }
        }
        .modifier(TemplateSectionVisibility(index: index, report: report.sectionVisibility))
    }

    /// The section's rows, then its footer as a footnote, at the card's inner margin where it's grouped.
    @ViewBuilder
    private func rowsAndFooter(inset: CGFloat) -> some View {
        TemplateRows(rows: rows, section: index, style: style, rowTapped: report.rowTapped)
        if !footer.isEmpty {
            footer
                .textRole(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, inset)
        }
    }
}

/// A section's header read as a heading, so the rotor moves from section to section: where it's one part, such as a
/// `Text`, that doesn't read a heading of its own. A ``SectionHeader`` keeps its own, so its action isn't read as
/// one; a header of several parts reads as the app made it.
///
/// The one owner of which section headers the templates read as headings, grouped or plain.
struct TemplateSectionHeading: View {
    let header: SubviewsCollection

    var body: some View {
        if TemplateSectionsLook.readsAsHeading(header.map(\.containerValues.carriesHeading)) {
            header
                .viewAccessibility(TemplateSectionsLook.heading)
        } else {
            header
        }
    }
}

/// Tells the report when any of a section comes into view and when it leaves, where the template asks.
private struct TemplateSectionVisibility: ViewModifier {
    let index: Int
    let report: (@MainActor (Int, Bool) -> Void)?

    func body(content: Content) -> some View {
        if let report {
            content.onScrollVisibilityChange(threshold: TemplateSectionsLook.visibleShare) { isVisible in
                report(index, isVisible)
            }
        } else {
            content
        }
    }
}

/// Rows the app gave as one group, drawn as a grouped section's rows on the theme's card surface: what a template
/// puts beside its sections, such as a profile row above settings or the destructive actions at the end of an info
/// page. Read with ``TemplateRowButtonStyle`` given to their buttons, as ``TemplateSectionList`` reads its rows.
struct TemplateGroupedRows<Content: View>: View {
    let content: Content
    var rowTapped: (@MainActor (TemplateRowPosition) -> Void)?
    /// The section number the rows report, where they're tapped.
    var section = 0

    var body: some View {
        Group(subviews: content.buttonStyle(TemplateRowButtonStyle())) { rows in
            TemplateRows(rows: rows, section: section, style: .grouped, rowTapped: rowTapped)
        }
    }
}

/// A section's rows, one under another: in the grouped style at the card's inner margin on the card surface, with
/// the theme's separator between them; in the plain style as they are.
private struct TemplateRows: View {
    let rows: SubviewsCollection
    let section: Int
    let style: TemplateSectionStyle
    let rowTapped: (@MainActor (TemplateRowPosition) -> Void)?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if !rows.isEmpty {
            let isGrouped = style == .grouped
            TemplateStack(isLazy: !isGrouped, spacing: isGrouped ? 0 : theme.spacing.small) {
                ForEach(rows.enumerated(), id: \.element.id) { index, row in
                    TemplateRow(
                        row: row,
                        position: TemplateRowPosition(section: section, index: index),
                        isGrouped: isGrouped,
                        showsSeparator: isGrouped && index < rows.count - 1,
                        rowTapped: rowTapped
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(TemplateCardSurface(isShown: isGrouped))
        }
    }
}

/// One row: the app's view, whose buttons are drawn as the row, and in the grouped style its inner margins and the
/// line under it. It tells each of its buttons, through the ``TemplateRowTap`` the button hands up, to report the
/// row's place as it runs, and again whenever the row moves.
private struct TemplateRow: View {
    let row: Subview
    let position: TemplateRowPosition
    let isGrouped: Bool
    let showsSeparator: Bool
    let rowTapped: (@MainActor (TemplateRowPosition) -> Void)?

    @State private var taps: [TemplateRowTaps.Handle] = []
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, isGrouped ? theme.spacing.medium : 0)
                .padding(.vertical, isGrouped ? theme.spacing.xSmall : 0)
                .onPreferenceChange(TemplateRowTaps.self) { handed in
                    taps = handed
                    connect(handed)
                }
            if showsSeparator {
                Separator(leadingInset: \.medium)
            }
        }
        .onChange(of: position) {
            connect(taps)
        }
    }

    /// Tells each button's tap to report this row's place, or nothing where the template reports no taps.
    private func connect(_ taps: [TemplateRowTaps.Handle]) {
        let tapped = TemplateSectionsLook.tapped(at: position, report: rowTapped)
        for handle in taps {
            handle.tap.tapped = tapped
        }
    }
}

/// The card surface under a grouped section's rows, or nothing.
private struct TemplateCardSurface: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            content.surface(.card)
        } else {
            content
        }
    }
}

/// What stands for a template's sections while they load, as blocks: cards of rows in the grouped style, and rows on
/// the background in the plain style, each row a line at the theme's least row height.
struct TemplateSectionsPlaceholder: View {
    let style: TemplateSectionStyle

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let isGrouped = style == .grouped
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            ForEach(0..<TemplateSectionsLook.placeholderSections, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(0..<TemplateSectionsLook.placeholderRows, id: \.self) { _ in
                        SkeletonBlock()
                            .frame(maxWidth: .infinity, minHeight: theme.density.minimumRowHeight)
                            .padding(.horizontal, isGrouped ? theme.spacing.medium : 0)
                    }
                }
                .modifier(TemplateCardSurface(isShown: isGrouped))
            }
        }
    }
}

/// The sections' rules: how rows are counted, when a section counts as in view, which headers VoiceOver reads as
/// headings, the order a row's tap runs in and what it reports, and how many blocks stand for the sections while they
/// load. Pure value code: it writes nothing to the log.
enum TemplateSectionsLook {
    /// A section's header read as a heading, so the rotor moves from section to section.
    static let heading = ViewAccessibility(traits: .isHeader)

    /// How much of a section must be in view for it to count as in view: the least share there is, so any of it. A
    /// share such as a quarter would never come into view for a section four times taller than the screen, and none
    /// at all would count a section that's out of view.
    static let visibleShare = Double.ulpOfOne

    /// How many sections of blocks stand for the sections while they load.
    static let placeholderSections = 2

    /// How many rows of blocks each placeholder section has.
    static let placeholderRows = 3

    /// Whether a section's header, of parts that each do or don't `carryHeadings` of their own, reads as a heading:
    /// where it's one part that doesn't.
    static func readsAsHeading(_ carryHeadings: [Bool]) -> Bool {
        carryHeadings == [false]
    }

    /// How many rows the sections hold, from the number in each.
    static func rowCount(_ sectionCounts: [Int]) -> Int {
        sectionCounts.reduce(0, +)
    }

    /// A row's button running: first `tapped`, which tells the template, then the button's own `action`, which is
    /// SwiftUI's trigger for the button and so isn't isolated to the main actor.
    @MainActor
    static func run(tapped: @MainActor () -> Void, action: () -> Void) {
        tapped()
        action()
    }

    /// What a button in the row at `position` calls as it runs: `report` with the row's place, or nil where the
    /// template reports no taps.
    static func tapped(
        at position: TemplateRowPosition,
        report: (@MainActor (TemplateRowPosition) -> Void)?
    ) -> (@MainActor () -> Void)? {
        report.map { report in { @MainActor in report(position) } }
    }
}
