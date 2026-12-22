import NamusKitCore
import SwiftUI

/// What a tab strip's tabs say to VoiceOver, how they look, and what choosing one does: pure value code, and the seam
/// its views go through.
@MainActor
enum TabStripLook {
    /// What VoiceOver asks of a tab: its activation chooses it, as a tap does.
    enum Action: Hashable, Sendable {
        case choose
    }

    /// The identity the chosen tab's line keeps as it moves from tab to tab.
    static let lineID = "chosenTabLine"

    /// What VoiceOver hears of the row: a container whose tabs keep their own elements.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(element: .container)
    }

    /// What VoiceOver hears of the tab titled `title`, at `index` of `total`: one button named by its title, which
    /// Voice Control answers to, selected while it's chosen (`isChosen`), then its count where it has one and its
    /// place, such as "12, 2 of 6". With no `title`, for a tab whose title is a view of the app's, the button is named
    /// by the words that view shows, as a button's label names it.
    static func tabAccessibility(
        title: Text?,
        count: Int?,
        index: Int,
        of total: Int,
        isChosen: Bool
    ) -> ViewAccessibility {
        let place = Text(PositionWords.ofTotal(index + 1, total))
        let counted = count.map { CountText.spokenText($0, noun: nil) }
        return ViewAccessibility(
            element: title == nil ? .asDrawn : .ignoringParts,
            label: title.map { .words(.given($0)) } ?? .own,
            value: SpokenList.joined([counted, place].compactMap { $0 }).map { .given($0) },
            traits: isChosen ? [.isButton, .isSelected] : .isButton,
            activation: ViewAccessibility.ActionValue(Action.choose),
            inputLabels: title.map { [.given($0)] } ?? []
        )
    }

    /// The look of a tab's title in the underline style: the emphasis role while it's chosen, heavier and in the main
    /// text colour, so the choice shows by more than its line; the body's type in the quieter text colour otherwise.
    static func titleLook(isChosen: Bool) -> TextLook {
        isChosen ? TextRole.emphasis.look : TextLook(.body, coloring: .secondary)
    }

    /// Whether the chosen tab's line slides to the next as the choice moves: where `motion` moves things; with Reduce
    /// Motion, or a theme whose motion is reduced, it fades there, in the reduced motion's short ease.
    static func slides(_ motion: Theme.MotionStyle) -> Bool {
        !motion.fadesTransitions
    }

    /// The space between tabs: the theme's small spacing between chips, its medium spacing between titles, which have
    /// no edge of their own to keep them apart.
    static func spacing(isUnderlined: Bool, in theme: ResolvedTheme) -> CGFloat {
        isUnderlined ? theme.spacing.medium : theme.spacing.small
    }

    /// Chooses the tab at `index` of `tabs`: writes its place through `writeChoice`, the log entry of the row's owner,
    /// then moves `selection` to it. The chosen tab stays chosen, writing nothing, as does a place outside `tabs`.
    /// Returns whether the choice moved.
    @discardableResult
    static func choose<Item: Hashable>(
        _ index: Int,
        in tabs: [Item],
        selection: Binding<Item>,
        writeChoice: (_ index: Int) -> Void
    ) -> Bool {
        guard tabs.indices.contains(index), tabs[index] != selection.wrappedValue else { return false }
        writeChoice(index)
        selection.wrappedValue = tabs[index]
        return true
    }
}

/// What a tab strip writes to the log, under "ui.tab-strip": the place of each tab a person chooses. Never a title.
struct TabStripEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.tab-strip"

    /// Events written to `log`, under the tab strip's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the tab at `index`.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }
}
