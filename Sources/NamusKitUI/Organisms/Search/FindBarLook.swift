import NamusKitCore
import SwiftUI

/// Where a find bar stands among the matches, what it shows and announces of that, and what its steps do.
enum FindBarLook {
    /// Where a find bar stands: the match shown, how many there are, and whether there are words to find.
    struct Position: Hashable, Sendable {
        /// The match shown, from 0, within the matches; 0 while there are none.
        let current: Int
        /// How many matches there are, never below 0.
        let total: Int
        /// Whether the field holds words.
        let hasWords: Bool

        /// The position the app gives: `current` kept within the `total` matches, and a total below 0 read as none.
        init(current: Int, total: Int, hasWords: Bool) {
            self.total = max(total, 0)
            self.current = self.total > 0 ? min(max(current, 0), self.total - 1) : 0
            self.hasWords = hasWords
        }

        /// Whether there's a match before the one shown, which the up button goes to.
        var hasPrevious: Bool {
            total > 0 && current > 0
        }

        /// Whether there's a match after the one shown, which the down button and Return go to.
        var hasNext: Bool {
            total > 0 && current < total - 1
        }
    }

    /// How many matches there are, in bands, as the log writes it: never the exact count of what the words found.
    enum MatchBand: String, Hashable, Sendable, CaseIterable, CustomStringConvertible {
        /// No matches.
        case none
        /// One match.
        case one
        /// From 2 to 9.
        case few
        /// 10 or more.
        case many

        /// The band of `total` matches.
        init(_ total: Int) {
            switch total {
            case ...0: self = .none
            case 1: self = .one
            case 2...9: self = .few
            default: self = .many
            }
        }

        /// The band in a word, as the log writes it.
        var description: String {
            rawValue
        }
    }

    /// How a step to the next match was asked for.
    enum StepSource: String, Hashable, Sendable, CustomStringConvertible {
        /// The down button, or its keyboard shortcut.
        case button
        /// Return in the field.
        case returnKey = "return"

        /// The source in a word, as the log writes it.
        var description: String {
            rawValue
        }
    }

    /// The symbol of the button to the match before: up, the way the matches go back in reading order, which no
    /// writing direction turns.
    static let previousSymbol = "chevron.up"
    /// The symbol of the button to the match after: down.
    static let nextSymbol = "chevron.down"

    /// How the position looks: the secondary role, with digits of one width, so "9 of 12" doesn't jump at "10 of 12".
    static let positionLook = TextLook(.secondary, usesMonospacedDigits: true)

    /// What the field shows until people type, unless the app gives its own words.
    static let promptWords = LocalizedStringResource(
        "Find",
        bundle: #bundle,
        comment: """
            Shown in the field of a bar that finds words in one conversation or one page, until people type: what \
            they type is found there, one match at a time.
            """
    )

    /// The name of the up button.
    static let previousWords = LocalizedStringResource(
        "Previous result",
        bundle: #bundle,
        comment: """
            The name of a button on a bar that finds words in one conversation or one page: it shows the match \
            before the one shown.
            """
    )

    /// The name of the down button.
    static let nextWords = LocalizedStringResource(
        "Next result",
        bundle: #bundle,
        comment: """
            The name of a button on a bar that finds words in one conversation or one page: it shows the match \
            after the one shown.
            """
    )

    /// "Result 2 of 12": what VoiceOver reads and announces of the match shown, counted from 1.
    static func resultWords(_ number: Int, of total: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "Result \(number) of \(total)",
            bundle: #bundle,
            comment: """
                What VoiceOver reads, and announces as it changes, of where a bar that finds words in one \
                conversation or one page stands: the match shown, then how many there are. Use %1$lld and %2$lld to \
                change their order.
                """
        )
    }

    /// What the bar shows of where it stands: "2 of 12", "No results" where the words find nothing, and nothing while
    /// the field is empty.
    static func shownWords(_ position: Position) -> LocalizedStringResource? {
        guard position.hasWords else { return nil }
        return position.total > 0 ? PositionWords.ofTotal(position.current + 1, position.total) : KitWords.nothingFound
    }

    /// What VoiceOver reads and announces of where the bar stands: "Result 2 of 12", "No results", or nothing while
    /// the field is empty.
    static func spokenWords(_ position: Position) -> LocalizedStringResource? {
        guard position.hasWords else { return nil }
        return position.total > 0 ? resultWords(position.current + 1, of: position.total) : KitWords.nothingFound
    }

    /// What VoiceOver hears of the position the bar shows: one element, read in words, never as bare numbers.
    static func positionAccessibility(_ position: Position) -> ViewAccessibility {
        .reading(.kit(spokenWords(position) ?? KitWords.nothingFound))
    }

    /// What the up button does: writes it, then runs the app's `onPrevious`, where there's a match before.
    static func previous(_ position: Position, events: FindBarEvents, onPrevious: () -> Void) {
        guard position.hasPrevious else { return }
        events.previousTapped()
        onPrevious()
    }

    /// What the down button and Return do: write it, with how it was asked for, then run the app's `onNext`, where
    /// there's a match after. Return at the last match does nothing.
    static func next(_ position: Position, source: StepSource, events: FindBarEvents, onNext: () -> Void) {
        guard position.hasNext else { return }
        events.nextTapped(source: source)
        onNext()
    }

    /// What a change of position does: announces where the bar now stands, in `locale` through `announcer`, while
    /// there are words, so VoiceOver hears it without moving there.
    @MainActor
    static func announce(from old: Position, to new: Position, locale: Locale, announcer: Announcer) {
        guard new != old, var words = spokenWords(new) else { return }
        words.locale = locale
        announcer.announce(String(localized: words))
    }
}

/// What a find bar writes to the log, under "ui.find-bar": how many matches there are, in bands, and each step, with
/// how it was asked for. Never the words or what they found.
struct FindBarEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.find-bar"

    /// Events written to `log`, under the bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The bar appeared, with `band` matches.
    func appeared(_ band: FindBarLook.MatchBand) {
        matches(band)
    }

    /// The band of how many matches there are changed to `band`.
    func changed(_ band: FindBarLook.MatchBand) {
        matches(band)
    }

    /// The bar went; nothing to write, since what it found was written as it appeared.
    func disappeared() {}

    /// Writes the band of how many matches there are.
    private func matches(_ band: FindBarLook.MatchBand) {
        log.debug("matches band=\(public: band)")
    }

    /// A person went to the match before.
    func previousTapped() {
        log.info("previousTapped")
    }

    /// A person went to the match after, by the button or by Return.
    func nextTapped(source: FindBarLook.StepSource) {
        log.info("nextTapped source=\(public: source)")
    }
}
