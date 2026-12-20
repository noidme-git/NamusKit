import NamusKitCore
import SwiftUI

/// How an action tile is shaped and grows, and what VoiceOver hears of it: pure value code, which writes nothing to the
/// log.
enum ActionTileLook {
    /// How far the symbol's shape grows with Dynamic Type: up to twice its size.
    static let growth = DynamicTypeGrowth.twice

    /// The shape the symbol sits on in `style`: a circle, or a square with the theme's medium corners, which the theme
    /// gives tiles; the symbol alone has none, and takes a circle's for its focus.
    static func shape(_ style: ActionTile.Style, in theme: ResolvedTheme) -> SurfaceShape {
        switch style {
        case .circle, .plain: .circle
        case .square: .roundedRectangle(radius: theme.corners.medium)
        }
    }

    /// The tone a tile's shape is filled in: `fill`, whatever the state, where a row of the kit's controls gives one;
    /// else `onTone` while a toggle is on; nil while it isn't filled.
    static func fillTone(isOn: Bool, onTone: Tone, fill: Tone?) -> Tone? {
        fill ?? (isOn ? onTone : nil)
    }

    /// How the word under the symbol looks: in the caption text role, or, over a picture, in the white a legibility
    /// scrim gives what's on it.
    static func wordLook(over backdrop: FloatingButtonStyle.Backdrop) -> TextLook {
        switch backdrop {
        case .content: TextRole.caption.look
        case .media: TextLook(.caption, coloring: .inherited)
        }
    }

    /// The colour of a symbol on an unfilled shape: the accent's, or, over a picture, the colour the surface over
    /// media gives what's on it.
    static func iconColoring(over backdrop: FloatingButtonStyle.Backdrop) -> Icon.Coloring {
        switch backdrop {
        case .content: .accent
        case .media: .inherited
        }
    }

    /// What VoiceOver adds to a tile that chooses, which reads its word as a button: the chosen choice's words, as
    /// its value.
    static func choiceAccessibility(chosen: Text?) -> ViewAccessibility {
        ViewAccessibility(value: chosen.map(ViewAccessibility.Words.given))
    }

    /// What VoiceOver adds to the tile's button, which reads its word: a toggle, selected while it's on; the count;
    /// how far the task has gone, as a whole percentage. Activating it runs the tile's tap, as a touch does.
    static func accessibility(isToggle: Bool, isOn: Bool, badgeCount: Int, progress: Double?) -> ViewAccessibility {
        let value: ViewAccessibility.Words? = if let progress {
            PercentReading.spokenValue(progress)
        } else if badgeCount > 0 {
            .formatted(badgeCount, format: IntegerFormatStyle<Int>.number)
        } else {
            nil
        }
        var accessibility = isToggle ? ViewAccessibility.toggle(isOn: isOn) : ViewAccessibility()
        accessibility.value = value
        accessibility.activation = ViewAccessibility.ActionValue(ActionTileAction.tap)
        return accessibility
    }
}

/// What activating an action tile asks for, through VoiceOver, Voice Control or Full Keyboard Access: its tap, which
/// runs its action or turns its toggle over.
enum ActionTileAction: Hashable, Sendable {
    /// Run the tile's tap.
    case tap
}

/// What an action tile writes to the log, under "ui.action-tile": each tap, and each choice in a tile that chooses, by
/// its place in the menu. Its toggles write through ``ToggleEvents`` under the same category. Never its word.
struct ActionTileEvents {
    private let log: Log

    /// The category its entries carry; a constant, read from anywhere.
    nonisolated static let category = "ui.action-tile"

    /// Events written to `log`, under the action tile's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the tile.
    func tapped() {
        log.info("tapped")
    }

    /// A person chose the choice at `index` in the tile's menu, or one the menu doesn't list.
    func chosen(index: Int?) {
        if let index {
            log.info("chosen index=\(index)")
        } else {
            log.info("chosen listed=false")
        }
    }
}
