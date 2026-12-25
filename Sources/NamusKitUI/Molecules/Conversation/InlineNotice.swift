import NamusKitCore
import SwiftUI

/// A short note centred in a timeline, between its items: a day ("Today"), an event ("Ada joined"), a security note
/// ("Messages are end-to-end encrypted. Learn More"), or the line above unread items ("3 unread messages"); and a pill
/// over a video ("Video paused", "Poor connection").
///
/// ```swift
/// InlineNotice(day: message.date)                                    // Today, Yesterday, Monday, 4 December 2026
/// InlineNotice("Ada joined")
/// InlineNotice("Messages are end-to-end encrypted.", systemImage: "lock.fill",
///              action: InlineNotice.Action("Learn More") { showSecurity() })
/// InlineNotice(Text("\(unread) unread messages"), style: .band)
/// InlineNotice("Video paused", systemImage: "video.slash.fill", onMedia: true)
/// ```
///
/// - States: a pill sized to its words, or a band across the timeline's width (``Style``); with or without a
///   symbol and an action; on the theme's chip surface over an opaque base, so a wallpaper behind it never changes
///   how it reads, or over media on the theme's surface over media. Its words wrap, centred,
///   and at accessibility text sizes the action goes under them.
///
/// VoiceOver reads its words as one element, a day as a heading, so people can move from day to day; an action is a
/// button of its own, read after the words. It writes to the log under "ui.inline-notice", at info, when a person
/// taps its action: never its words.
///
/// Don't use it for something people must answer: that's a ``Banner``. Don't put more than a sentence and one action
/// in it.
///
/// - Made of: an ``Icon``, its words in a text role, or a ``TimestampText`` for a day, and a button in the kit's text
///   button style, on the theme's chip surface or its surface over media, its padding above and below kept at least
///   the room for marks past the line (``TextMarkPadding``).
/// - Used by: ``ParticipantTile``, and an app's conversations and timelines and its call screens over video.
public struct InlineNotice: View {
    /// How a notice is laid out.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// Sized to its words, in a capsule: a day, an event, a note over video.
        case pill
        /// Across the whole width, with no corners: the line above unread items.
        case band
    }

    /// A button after a notice's words, such as "Learn More".
    public struct Action {
        let title: Text
        let perform: () -> Void

        /// Creates an action titled by a localized string from the app's main bundle.
        ///
        /// - Parameters:
        ///   - titleKey: The button's words.
        ///   - perform: What the button does.
        public init(_ titleKey: LocalizedStringKey, perform: @escaping () -> Void) {
            self.init(Text(titleKey), perform: perform)
        }

        /// Creates an action titled by a localized string resource, such as one from a package's own bundle.
        @_disfavoredOverload
        public init(_ titleResource: LocalizedStringResource, perform: @escaping () -> Void) {
            self.init(Text(titleResource), perform: perform)
        }

        /// Creates an action titled by a string shown as it is.
        @_disfavoredOverload
        public init<Title: StringProtocol>(_ title: Title, perform: @escaping () -> Void) {
            self.init(Text(title), perform: perform)
        }

        /// Creates an action titled by a `Text` you have formatted.
        ///
        /// - Parameters:
        ///   - title: The button's words.
        ///   - perform: What the button does.
        public init(_ title: Text, perform: @escaping () -> Void) {
            self.title = title
            self.perform = perform
        }
    }

    private let words: InlineNoticeWords
    private let systemImage: String?
    private let style: Style
    private let isOnMedia: Bool
    private let action: Action?

    /// Creates a notice of a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The note's words.
    ///   - systemImage: An SF Symbol before the words; none by default.
    ///   - style: A pill, the default, or a band across the width.
    ///   - onMedia: Whether the notice sits over a video or a photo; false by default.
    ///   - action: A button after the words; none by default.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String? = nil,
        style: Style = .pill,
        onMedia: Bool = false,
        action: Action? = nil
    ) {
        self.init(Text(titleKey), systemImage: systemImage, style: style, onMedia: onMedia, action: action)
    }

    /// Creates a notice of a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String? = nil,
        style: Style = .pill,
        onMedia: Bool = false,
        action: Action? = nil
    ) {
        self.init(Text(titleResource), systemImage: systemImage, style: style, onMedia: onMedia, action: action)
    }

    /// Creates a notice of a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String? = nil,
        style: Style = .pill,
        onMedia: Bool = false,
        action: Action? = nil
    ) {
        self.init(Text(title), systemImage: systemImage, style: style, onMedia: onMedia, action: action)
    }

    /// Creates a notice of a `Text` you have formatted, such as one with a count.
    ///
    /// - Parameters:
    ///   - title: The note's words.
    ///   - systemImage: An SF Symbol before the words; none by default.
    ///   - style: A pill, the default, or a band across the width.
    ///   - onMedia: Whether the notice sits over a video or a photo; false by default.
    ///   - action: A button after the words; none by default.
    public init(
        _ title: Text,
        systemImage: String? = nil,
        style: Style = .pill,
        onMedia: Bool = false,
        action: Action? = nil
    ) {
        words = .text(title)
        self.systemImage = systemImage
        self.style = style
        isOnMedia = onMedia
        self.action = action
    }

    /// Creates the notice of a day between a timeline's items: "Today", "Yesterday", the weekday within the last week,
    /// else the full date, which VoiceOver reads as a heading.
    ///
    /// - Parameters:
    ///   - day: Any moment in the day.
    ///   - style: A pill, the default, or a band across the width.
    public init(day: Date, style: Style = .pill) {
        words = .day(day)
        systemImage = nil
        self.style = style
        isOnMedia = false
        action = nil
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The notice.
    public var body: some View {
        let tokens = theme.components.inlineNotice
        let padding = tokens.padding(in: theme)
        let shape = InlineNoticeLook.shape(style, in: theme)
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.xSmall,
            stackedSpacing: theme.spacing.xxSmall,
            stackedAlignment: .center
        )
        layout {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
                if let systemImage {
                    Icon(systemImage: systemImage, coloring: .inherited)
                }
                switch words {
                case .text(let text): text
                case .day(let day): TimestampText(day, style: .day)
                }
            }
            .viewAccessibility(InlineNoticeLook.wordsAccessibility(isDay: words.isDay))
            if let action {
                Button {
                    Self.perform(action, events: InlineNoticeEvents(log: log))
                } label: {
                    action.title
                }
                .modifier(InlineNoticeActionStyle(isOnMedia: isOnMedia))
            }
        }
        .textLook(TextLook(tokens.resolvedTextRole, coloring: .inherited))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .textMarkPadding(.vertical, padding.vertical)
        .padding(.horizontal, padding.horizontal)
        .frame(maxWidth: style == .band ? .infinity : nil)
        .surface(isOnMedia ? .overlayOnMedia : .chip, in: shape)
        .background(isOnMedia ? Color.clear : theme.palette.background, in: shape)
        .viewAccessibility(InlineNoticeLook.accessibility)
    }

    /// What a tap on the action does: writes it to `events`, then runs it.
    static func perform(_ action: Action, events: InlineNoticeEvents) {
        events.actionTapped()
        action.perform()
    }
}

/// A notice's words: the app's, or a day's.
enum InlineNoticeWords {
    /// The app's words.
    case text(Text)
    /// A day, written as a timeline names it.
    case day(Date)

    /// Whether it's a day, which VoiceOver reads as a heading.
    var isDay: Bool {
        if case .day = self { true } else { false }
    }
}

/// What an inline notice draws and what VoiceOver hears of it: pure value code, which writes nothing to the log.
enum InlineNoticeLook {
    /// The notice's shape: a capsule, or the small controls' rounded rectangle, for a pill; a rectangle for a band.
    static func shape(_ style: InlineNotice.Style, in theme: ResolvedTheme) -> SurfaceShape {
        switch style {
        case .pill: theme.corners.smallControl
        case .band: .rectangle
        }
    }

    /// What VoiceOver hears of the notice: a group whose words and action keep their own elements, so the action
    /// stays a button, read after the words.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the words: one element joining the symbol, which is decoration, and the words; a day
    /// is a heading.
    static func wordsAccessibility(isDay: Bool) -> ViewAccessibility {
        ViewAccessibility(element: .combined, traits: isDay ? .isHeader : [])
    }
}

/// The action's look: the kit's text button in the accent on the chip surface; over media, the surface's own colour
/// in the emphasis role's weight, as the accent may not read there.
private struct InlineNoticeActionStyle: ViewModifier {
    let isOnMedia: Bool

    func body(content: Content) -> some View {
        if isOnMedia {
            content
                .buttonStyle(MarkButtonStyle())
                .textLook(TextLook(.emphasis, textStyle: .caption, coloring: .inherited))
        } else {
            content.buttonStyle(TextButtonStyle())
        }
    }
}

/// What an inline notice writes to the log, under "ui.inline-notice": a person tapping its action. Never its words.
struct InlineNoticeEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.inline-notice"

    /// Events written to `log`, under the notice's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the notice's action.
    func actionTapped() {
        log.info("actionTapped")
    }
}

#Preview("Inline notice") {
    ThemesPreview {
        InlineNotice(day: .now)
        InlineNotice(String("Ada joined"))
        InlineNotice(
            String("Messages are end-to-end encrypted."),
            systemImage: "lock.fill",
            action: InlineNotice.Action(String("Learn More")) {}
        )
        InlineNotice(String("3 unread messages"), style: .band)
        MediaBackdrop {
            InlineNotice(String("Video paused"), systemImage: "video.slash.fill", onMedia: true)
        }
    }
}
