import NamusKitCore
import SwiftUI

/// What a completion list's keys and choices do, what it announces, and how it reads to VoiceOver.
enum CompletionListLook {
    /// Which way an arrow key moves the highlight.
    enum Move: Sendable {
        case up // swiftlint:disable:this identifier_name - up and down, the arrow keys' words, read best
        case down
    }

    /// What chose a row: a tap, or Return on the highlighted row.
    enum Source: Sendable, CaseIterable {
        case tap
        case keyboard
    }

    /// The action VoiceOver's escape runs: closing the list.
    enum Close: Hashable, Sendable {
        case list
    }

    /// The keys the list answers while it shows: the arrows move the highlight, Return chooses, Escape closes.
    static let keys: Set<KeyEquivalent> = [.upArrow, .downArrow, .return, .escape]

    /// The surface the highlighted row is drawn on: the background, selected, as a highlighted row of a table is, so
    /// it takes the accent's quiet colour, and an edge where the theme outlines selection.
    static let highlight = SurfaceRequest(role: .background, isSelected: true)

    /// The list: a group after the field whose rows are buttons of their own, and whose escape closes it.
    static let accessibility = ViewAccessibility(element: .container, escape: ViewAccessibility.ActionValue(Close.list))

    /// The most the list reaches past its field when its tokens give none, in points as drawn: room for a few rows,
    /// which keeps a list over a composer clear of a phone's navigation bar while the keyboard is up.
    static let standardMaximumHeight: CGFloat = 240

    /// The most the list reaches past its field in `theme`, its rows scrolling past it: its tokens', or
    /// ``standardMaximumHeight``, whatever the density, since the room on screen doesn't grow with it.
    static func maximumHeight(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.length(theme.components.completionList.maximumHeight ?? standardMaximumHeight)
    }

    /// What VoiceOver hears of a row's button besides its words: selected while `isHighlighted`, as the row Return
    /// chooses, so people using a keyboard with VoiceOver, Switch Control or Voice Control know which it is.
    static func rowAccessibility(isHighlighted: Bool) -> ViewAccessibility {
        ViewAccessibility(traits: isHighlighted ? .isSelected : [])
    }

    /// The row highlighted once an arrow key moves `moving` from `current` among `count` rows: from none, the first
    /// going down and the last going up; it stops at either end; none while there are no rows.
    static func highlight(after current: Int?, moving: Move, count: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current else {
            return moving == .down ? 0 : count - 1
        }
        let moved = moving == .down ? current + 1 : current - 1
        return min(max(moved, 0), count - 1)
    }

    /// What choosing `item`, the row at `index`, from `source` does: writes it, hands the app the item through
    /// `onChoose`, and closes the list.
    static func choose<Item>( // swiftlint:disable:this function_parameter_count - the row's, then the view's own
        _ item: Item,
        at index: Int,
        source: Source,
        isPresented: Binding<Bool>,
        events: CompletionListEvents,
        onChoose: (Item) -> Void
    ) {
        events.chosen(index: index, source: source)
        onChoose(item)
        isPresented.wrappedValue = false
    }

    /// What Return does: chooses the `highlighted` row among `items`, and says it did; with none highlighted it does
    /// nothing, and says so, so Return goes on to the field.
    static func returnPressed<Item>(
        highlighted: Int?,
        items: [Item],
        isPresented: Binding<Bool>,
        events: CompletionListEvents,
        onChoose: (Item) -> Void
    ) -> Bool {
        guard let highlighted, items.indices.contains(highlighted) else { return false }
        choose(
            items[highlighted],
            at: highlighted,
            source: .keyboard,
            isPresented: isPresented,
            events: events,
            onChoose: onChoose
        )
        return true
    }

    /// "3 suggestions": what VoiceOver hears of how many rows show.
    static func countWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) suggestions",
            bundle: #bundle,
            comment: """
                What VoiceOver announces as a list of completions appears by a text field while a person types, and as \
                it changes, such as the people a mention can name: how many there are. The one form is for a single \
                suggestion.
                """
        )
    }

    /// What a change from `old` rows to `new` does: announces how many there are now, in `locale` through `announcer`,
    /// so VoiceOver hears it without moving there; nothing when it's unchanged or there are none.
    @MainActor
    static func announce(from old: Int, to new: Int, locale: Locale, announcer: Announcer) {
        guard new != old, new > 0 else { return }
        var words = countWords(new)
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}

/// What a completion list writes to the log, under "ui.completion-list": how many rows show, and each choice, with
/// its place and what chose it. Never the rows' words.
struct CompletionListEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.completion-list"

    /// Events written to `log`, under the list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The list appeared, with `count` rows.
    func appeared(_ count: Int) {
        shown(count)
    }

    /// The number of rows changed to `count` while it showed.
    func changed(_ count: Int) {
        shown(count)
    }

    /// The list went; nothing to write, since what it showed was written as it appeared.
    func disappeared() {}

    /// A row was chosen: the one at `index`, from `source`.
    func chosen(index: Int, source: CompletionListLook.Source) {
        log.info("chosen index=\(index) source=\(name: source)")
    }

    /// Writes how many rows show.
    private func shown(_ count: Int) {
        log.debug("shown count=\(count)")
    }
}
