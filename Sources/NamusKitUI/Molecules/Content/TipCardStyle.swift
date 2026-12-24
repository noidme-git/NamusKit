import NamusKitCore
import SwiftUI
import TipKit

/// Draws an app's TipKit tips on the theme's card: the tip's image, its title and message, its actions, and a button
/// that closes it.
///
/// TipKit decides when a tip shows, by the rules the app gives the tip, and the style draws it while it does. Its words
/// are the tip's: the title says what people can do, in a few words, and the message says more. The image, a symbol or
/// a picture, is fitted to a square the size of title 2 type, its top level with the words' top, so it takes the same
/// room whatever the app gives and grows with Dynamic Type; a symbol is drawn in the accent's text colour. Each
/// action is a ``TextButtonStyle`` button in the accent that runs what the tip gave it, as TipKit's own look does. The
/// close button is the kit's small borderless ``IconButton``, named "Close" in the kit's own strings, which Voice
/// Control also answers to as "Dismiss"; it invalidates the tip as closed by the person, so TipKit doesn't show it
/// again.
///
/// ```swift
/// TipView(starringTip)
///     .tipViewStyle(TipCardStyle())
/// ```
///
/// Apply it to a tip shown in place without an arrow, on its `TipView` as above, which then draws only what the style
/// draws: no background, padding or corners of its own. Leave a tip with an arrow in TipKit's own look: one shown in
/// place with an arrow edge, `TipView(_:arrowEdge:action:)`, or as a popover, `popoverTip(_:arrowEdge:action:)`.
/// Under a style of the app's, TipKit still keeps room for the arrow on its edge but draws none there, so the card
/// would sit beside an empty band and point at nothing. Set the style on the `TipView` itself, not on a view that also
/// holds popover tips. A tip in place in TipKit's own look takes the tint `theme(_:)` sets; a popover's bubble is the
/// system's, so check its colours on a device.
///
/// VoiceOver reads the tip's title and message as one element, then its actions, then the close button. The image is
/// decoration, as the title says what it means. At accessibility text sizes the image, the words and the close button
/// stack, so the words keep the card's width. Every part starts at the leading edge, so the card mirrors in
/// right-to-left languages. The card adds no motion: TipKit shows the tip and takes it away.
///
/// It writes to the log under "ui.tip": at debug when a tip shows, with the tip's identifier redacted; at info when a
/// person taps an action, with the action's place among the tip's actions, and when they close the tip. Never the
/// tip's words or its image.
///
/// - Made of: the tip's image in the accent, its title and message, its actions in ``TextButtonStyle``, and an
///   ``IconButton`` that closes it, on the theme's card surface.
/// - Used by: an app's tips shown in place without an arrow.
public struct TipCardStyle: TipViewStyle {
    /// Creates the style.
    public init() {}

    /// Draws the tip on the theme's card.
    public func makeBody(configuration: Configuration) -> some View {
        let tip = configuration.tip
        return Card(
            tipID: tip.id,
            image: configuration.image,
            title: configuration.title,
            message: configuration.message,
            actions: configuration.actions.map { action in
                Action(id: action.id, title: action.label(), perform: action.handler)
            },
            close: { tip.invalidate(reason: .tipClosed) }
        )
    }
}

extension TipCardStyle {
    /// One of a tip's actions, as the card draws it.
    package struct Action: Identifiable {
        /// The action's identifier, which TipKit keeps from one drawing of the tip to the next.
        package let id: String
        /// The action's words.
        let title: Text
        /// What the action does.
        let perform: @MainActor () -> Void

        /// An action identified by `id`, titled `title`, that does `perform`.
        package init(id: String, title: Text, perform: @escaping @MainActor () -> Void) {
            self.id = id
            self.title = title
            self.perform = perform
        }
    }

    /// A tip on the theme's card, drawn from plain values: what the style draws for each tip.
    package struct Card: View {
        /// The tip's identifier, which the log writes only redacted.
        let tipID: String
        let image: Image?
        let title: Text?
        let message: Text?
        let actions: [Action]
        /// Closes the tip for good.
        let close: @MainActor () -> Void

        @Environment(\.resolvedTheme) private var theme
        @EnvironmentLog private var log

        /// The tip `tipID`, with `image`, `title`, `message` and `actions`, closed for good by `close`.
        package init(
            tipID: String,
            image: Image?,
            title: Text?,
            message: Text?,
            actions: [Action],
            close: @escaping @MainActor () -> Void
        ) {
            self.tipID = tipID
            self.image = image
            self.title = title
            self.message = message
            self.actions = actions
            self.close = close
        }

        package var body: some View {
            // The close button sits on the title's first line, as a banner's does; the image's top is level with the
            // words', since a picture has no text baseline of its own. Stacked, the three go one under another.
            let line = theme.sideBySideLayout(
                alignment: .firstTextBaseline,
                spacing: theme.spacing.small,
                stackedSpacing: theme.spacing.small
            )
            let imageAndWords = theme.sideBySideLayout(
                alignment: .top,
                spacing: theme.spacing.small,
                stackedSpacing: theme.spacing.small
            )
            line {
                imageAndWords {
                    if let image {
                        TipCardImage(image: image)
                    }
                    VStack(alignment: .leading, spacing: theme.spacing.small) {
                        TipCardWords(title: title, message: message)
                        ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                            Button {
                                Self.perform(action, at: index, events: TipCardEvents(log: log))
                            } label: {
                                action.title
                            }
                            .buttonStyle(TextButtonStyle())
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                InPlaceCloseButton(tone: .accent) {
                    Self.close(close, events: TipCardEvents(log: log))
                }
            }
            .padding(theme.spacing.medium)
            .surface(.card)
            .viewAccessibility(Self.accessibility)
            .onAppear { TipCardEvents(log: log).shown(id: tipID) }
            .onChange(of: tipID) { _, id in TipCardEvents(log: log).shown(id: id) }
        }

        /// The text style a tip's image is sized to.
        static let imageTextStyle = Font.TextStyle.title2

        /// The side of the square a tip's image is fitted to, while text is drawn at `textScale` times its default
        /// size: the size of the image's text style, grown with it.
        static func imageSide(textScale: CGFloat) -> CGFloat {
            Typography.pointSize(of: imageTextStyle) * textScale
        }

        /// What VoiceOver hears of a tip: a group whose parts keep their own elements, so its words are read and its
        /// actions and close button stay buttons. The group has no label of its own, which VoiceOver would read before
        /// the title and so say the title twice.
        static var accessibility: ViewAccessibility {
            ViewAccessibility(element: .container)
        }

        /// What VoiceOver hears of a tip's words: its title and message as one element.
        static var wordsAccessibility: ViewAccessibility {
            ViewAccessibility(element: .combined)
        }

        /// What an action's button does: writes to `events` that a person tapped the action at `index` among the
        /// tip's actions, then runs it.
        static func perform(_ action: Action, at index: Int, events: TipCardEvents) {
            events.actionTapped(index: index)
            action.perform()
        }

        /// What the close button does: writes to `events` that a person closed the tip, then runs `close`.
        static func close(_ close: @MainActor () -> Void, events: TipCardEvents) {
            events.dismissed()
            close()
        }
    }
}

/// A tip's title and message, in their own view, so they're drawn again only when they change: one element for
/// VoiceOver.
private struct TipCardWords: View {
    let title: Text?
    let message: Text?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            if let title {
                title
                    .textLook(TextLook(.headline))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let message {
                message
                    .textLook(TextLook(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .viewAccessibility(TipCardStyle.Card.wordsAccessibility)
    }
}

/// A tip's image, fitted to its square: a font sizes a symbol but not a picture, which would otherwise draw at its own
/// size. Decoration, which VoiceOver skips, as the title says what it means.
private struct TipCardImage: View {
    let image: Image

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: TipCardStyle.Card.imageTextStyle) private var textScale

    var body: some View {
        let side = TipCardStyle.Card.imageSide(textScale: textScale)
        image
            .resizable()
            .scaledToFit()
            .font(theme.typography.font(TipCardStyle.Card.imageTextStyle))
            .foregroundStyle(theme.palette.accent.text)
            .frame(width: side, height: side)
            .viewAccessibility(.hidden)
    }
}

#Preview("Tip card") {
    ThemesPreview {
        VStack(alignment: .leading) {
            TipCardStyle.Card(
                tipID: "starring",
                image: Image(systemName: "star"),
                title: Text(verbatim: "Star a message"),
                message: Text(verbatim: "Starred messages stay at the top of the chat."),
                actions: [TipCardStyle.Action(id: "learn-more", title: Text(verbatim: "Learn more")) {}],
                close: {}
            )
            TipCardStyle.Card(
                tipID: "swipe-to-reply",
                image: nil,
                title: Text(verbatim: "Swipe a message to reply to it"),
                message: nil,
                actions: [],
                close: {}
            )
        }
        .frame(width: 300)
    }
}

/// What a tip on the theme's card writes to the log, under "ui.tip": a tip shown, an action tapped, a tip closed.
struct TipCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.tip"

    /// Events written to `log`, under the tip's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The tip with the identifier `id` showed. The identifier is the app's, and can say what a person has been
    /// doing, so it's written redacted.
    func shown(id: String) {
        log.debug("shown id=\(redacted: id)")
    }

    /// A person tapped the action at `index` among the tip's actions.
    func actionTapped(index: Int) {
        log.info("actionTapped index=\(index)")
    }

    /// A person closed the tip with its close button.
    func dismissed() {
        log.info("dismissed")
    }
}
