import NamusKitCore
import SwiftUI

/// The floating row of quick reactions over an item a person holds, with "+" for every emoji: choosing one reacts with
/// it, and choosing the one already chosen takes it back.
///
/// ```swift
/// @State private var mine: ReactionSummary.Content?
///
/// ReactionPicker(
///     [.emoji("👍"), .emoji("❤️"), .emoji("😂"), .emoji("😮"), .emoji("😢"), .emoji("🙏")],
///     selection: $mine
/// ) {
///     showEmojiKeyboard()
/// }
/// ```
///
/// - States: nothing chosen, or one choice chosen, drawn on the theme's selected chip surface, a shape as well as a
///   colour; it comes in with the theme's motion. Each choice a person makes plays the theme's selection haptic; a
///   change the app makes to `selection`, such as a reaction it brings from another device, plays none.
/// - Interactions: a tap on a choice sets `selection` to it, or to nil when it's the one already chosen; "+" calls
///   `onMore`, where the app shows every emoji.
///
/// VoiceOver reads each choice as a button, "React with 👍", which it names, or with a symbol's words, and the chosen
/// one as selected; then "More reactions". Voice Control answers to the same words, and each choice shows the theme's
/// focus ring and takes taps over at least ``HitArea/minimumSize``. It writes to the log under "ui.reaction-picker", at
/// info, a choice made, with its place in the row, a choice taken back, and "+" tapped: never the emoji.
///
/// Don't use it to show the reactions an item has: that's ``ReactionStrip``. Keep the row short, six or so: "+" is
/// for the rest.
///
/// - Made of: a button for each emoji or ``Icon``, an ``IconButton`` for "+", on the theme's floating surface.
/// - Used by: `previewMenu(isPresented:actions:reactions:reaction:onMoreReactions:)`, over the held view, and an
///   app's message menus and posts.
public struct ReactionPicker: View {
    private let choices: [ReactionSummary.Content]
    private let selection: Binding<ReactionSummary.Content?>
    private let onMore: () -> Void

    /// Creates a reaction picker.
    ///
    /// - Parameters:
    ///   - choices: The quick reactions, in the order they show, each once, where it first comes: a reaction is its
    ///     emoji, or its symbol, whatever its words.
    ///   - selection: The person's reaction: one of the choices, or nil for none.
    ///   - onMore: What "+" does, such as showing every emoji.
    public init(
        _ choices: [ReactionSummary.Content],
        selection: Binding<ReactionSummary.Content?>,
        onMore: @escaping () -> Void
    ) {
        self.choices = choices.uniqued(by: \.id)
        self.selection = selection
        self.onMore = onMore
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The choices a person made, each marked with the theme's selection haptic: a change the app makes to the
    /// selection plays none.
    @State private var choicesMade = 0

    /// The picker.
    public var body: some View {
        let tokens = theme.components.reactionPicker
        HStack(spacing: tokens.spacing(in: theme)) {
            ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                let isChosen = selection.wrappedValue == choice
                let reading = ReactionPickerLook.accessibility(of: choice, isChosen: isChosen)
                Button {
                    personChose(choice, at: index)
                } label: {
                    ReactionChoice(content: choice, textStyle: tokens.resolvedEmojiTextStyle, isChosen: isChosen)
                }
                .buttonStyle(MarkButtonStyle(focusShape: theme.corners.squareControl))
                .viewAccessibility(reading) { (_: ReactionPickerLook.Action) in
                    personChose(choice, at: index)
                }
            }
            IconButton(title: Text(ReactionPickerLook.more), systemImage: "plus", style: .borderless, role: nil) {
                ReactionPickerEvents(log: log).moreTapped()
                onMore()
            }
        }
        .padding(theme.spacing.xSmall)
        .surface(.floatingControl, in: theme.corners.control)
        .haptic(.selection, trigger: choicesMade)
        .motionTransition(.opacity.combined(with: .scale(0.9, anchor: .bottom)))
        .viewAccessibility(ReactionPickerLook.accessibility)
    }

    /// What a person's choice of `choice`, at `index`, does, by a tap or activated: marks it with the haptic, then
    /// chooses it.
    private func personChose(_ choice: ReactionSummary.Content, at index: Int) {
        choicesMade += 1
        Self.choose(choice, at: index, in: selection, events: ReactionPickerEvents(log: log))
    }

    /// What a tap on `choice` does: sets `selection` to it, or to nil when it's already chosen, and writes which.
    static func choose(
        _ choice: ReactionSummary.Content,
        at index: Int,
        in selection: Binding<ReactionSummary.Content?>,
        events: ReactionPickerEvents
    ) {
        if selection.wrappedValue == choice {
            selection.wrappedValue = nil
            events.removed()
        } else {
            selection.wrappedValue = choice
            events.chosen(index: index)
        }
    }
}

/// One choice: its emoji, or its symbol, at the tokens' text style, on the selected chip surface while it's chosen.
private struct ReactionChoice: View {
    let content: ReactionSummary.Content
    let textStyle: Font.TextStyle
    let isChosen: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Group {
            switch content {
            case .emoji(let emoji):
                Text(verbatim: emoji)
                    .font(theme.typography.font(textStyle))
            case .symbol(let systemImage, _):
                Icon(systemImage: systemImage, coloring: .accent, textStyle: textStyle)
            }
        }
        .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
        .modifier(ReactionChosenSurface(isChosen: isChosen))
    }
}

/// The selected chip surface under the chosen choice, in the square controls' shape; nothing under the others.
private struct ReactionChosenSurface: ViewModifier {
    let isChosen: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        if isChosen {
            content.surface(.chip, in: theme.corners.squareControl, isSelected: true)
        } else {
            content
        }
    }
}

/// What VoiceOver hears of a reaction picker: pure value code, which writes nothing to the log.
enum ReactionPickerLook {
    /// What activating a choice asks of the picker.
    enum Action: Hashable, Sendable {
        /// Choose it, as a tap does.
        case choose
    }

    /// A group whose choices and "+" keep their own buttons.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of a choice: "React with 👍", or with a symbol's words, as a button, whose activation
    /// chooses it as a tap does; selected while it's the person's reaction. Voice Control answers to the same words,
    /// and to the emoji or the symbol's words alone.
    static func accessibility(of choice: ReactionSummary.Content, isChosen: Bool) -> ViewAccessibility {
        let name: Text = switch choice {
        case .emoji(let emoji): Text(verbatim: emoji)
        case .symbol(_, let title): title
        }
        let label = ViewAccessibility.Words.given(reactWith(name))
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(label),
            traits: isChosen ? .isSelected : [],
            activation: ViewAccessibility.ActionValue(Action.choose),
            inputLabels: [label, .given(name)]
        )
    }

    /// "React with 👍".
    static func reactWith(_ name: Text) -> Text {
        Text(
            "React with \(name)",
            bundle: #bundle,
            comment: """
                VoiceOver's name for a quick reaction button: React with, then the emoji's name or the reaction's \
                words.
                """
        )
    }

    /// "More reactions": the name of "+".
    static var more: LocalizedStringResource {
        LocalizedStringResource(
            "More reactions",
            bundle: #bundle,
            comment: "VoiceOver's name for the + button after the quick reactions, which shows every emoji."
        )
    }
}

/// What a reaction picker writes to the log, under "ui.reaction-picker": a choice made, with its place in the row, a
/// choice taken back, and "+" tapped. Never the emoji.
struct ReactionPickerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.reaction-picker"

    /// Events written to `log`, under the reaction picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the reaction at `index`, from the first.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }

    /// A person took their reaction back.
    func removed() {
        log.info("removed")
    }

    /// A person tapped "+".
    func moreTapped() {
        log.info("moreTapped")
    }
}

#Preview("Reaction picker") {
    ThemesPreview {
        ReactionPicker(
            [.emoji("👍"), .emoji("❤️"), .emoji("😂"), .emoji("😮")],
            selection: .constant(.emoji("❤️")),
            onMore: {}
        )
        ReactionPicker(
            [.emoji("👍"), .symbol(systemImage: "hand.thumbsup.fill", title: Text(verbatim: "Like"))],
            selection: .constant(nil),
            onMore: {}
        )
    }
}
