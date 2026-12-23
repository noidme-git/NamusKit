import NamusKitCore
import SwiftUI

/// The title of a conversation with one person, or of their profile, in the navigation bar: their avatar, their name
/// with what was checked about them and their status after it, and a line under it that says what they're doing,
/// whether they're around, or what the app wants said, such as a group's members.
///
/// The line shows the first of these there is: what the person is composing, as "typing…", in the accent; the app's
/// `subtitle`; then their presence in words, "Online", "Active today" or when they were last seen, which updates as
/// each day starts. A hidden presence and no subtitle leave the name alone. After the name come the marks the app
/// gives: each kind checked once, as a mark without words, then one status, such as "Top rated", whose words, then its
/// symbol, give way where the bar is narrow before the name is cut short. The avatar shows their photo over their
/// initials; the presence is said in the line, not drawn on the avatar. With `action`, a tap anywhere on it runs it,
/// such as opening the person's profile, and `accessibilityHint` tells VoiceOver what it does.
///
/// ```swift
/// PersonTitle(
///     contact.name,
///     image: contact.photo,
///     colorSeed: contact.id,
///     presence: contact.presence,
///     accessibilityHint: Text("Shows contact info")
/// ) {
///     router.showProfile(contact.id)
/// }
/// ```
///
/// - States: composing (text, audio, a photo or file); the app's line; online, active today, last seen; no line;
///   checks and a status after the name.
/// - Interactions: with `action`, a tap, or VoiceOver's activation, runs it.
///
/// VoiceOver reads it as one element, the name, the marks after it, then the line, as "Asha, Phone verified,
/// typing…", the marks read whole whichever of them show; with `action` it's a button, read with the app's hint, and
/// Voice Control answers to the name alone, which stays as the line changes. The avatar adds nothing: the name is
/// already read. A navigation bar doesn't grow with the text, so neither does the title: the name and the line keep a
/// line each, cut short where they're longer, and the text grows no larger than the largest of the standard sizes; at
/// the accessibility sizes a long press shows it large, as the system's bar titles do. The avatar's size and the space
/// beside it come from ``PersonTitleTokens``; the avatar sits at the leading edge, mirrored in right-to-left
/// languages.
///
/// It writes to the log under "ui.person-title": at info a tap. Never the name or the line.
///
/// Don't use it for a list of people: that's a ``ListRow`` or a ``ThreadRow``. Don't use it for a call's screen:
/// that's a ``CallHeader``.
///
/// - Made of: an ``Avatar`` with its photo, the name and the line in text roles, ``VerificationBadge``s and a
///   highlight after the name, a ``TimestampText`` for when the person was last seen, and, with `action`, a `Button`
///   in the kit's mark style.
/// - Used by: an app's conversation and profile screens.
public struct PersonTitle: View {
    private let name: String
    private let image: ImageReference?
    private let colorSeed: String?
    private let verifications: [VerificationKind]
    private let highlight: Highlight?
    private let presence: Presence
    private let subtitle: Text?
    private let accessibilityHint: Text?
    private let action: (() -> Void)?

    /// Creates a person's title.
    ///
    /// - Parameters:
    ///   - name: The person's name, shown and read.
    ///   - image: The person's photo, which the app's image loader loads; nil for their initials.
    ///   - colorSeed: What picks their colour; pass a stable identifier when names can change. The name by default.
    ///   - verifications: What the app says was checked about them, each kind shown once after the name as a mark
    ///     without words; none by default.
    ///   - highlight: One status shown after the name and its checks, such as "Top rated"; none by default.
    ///   - presence: Whether they're around or composing, as the app knows it; hidden by default.
    ///   - subtitle: The app's own line, shown unless the person is composing, such as a group's members, or what the
    ///     conversation is about, such as a subject's title.
    ///   - accessibilityHint: What VoiceOver says a tap does, after the name and the line, such as "Shows contact
    ///     info"; nil, the default, says nothing more. Read only with `action`.
    ///   - action: What a tap does, such as opening the person's profile; nil, the default, for a title that only
    ///     shows.
    public init(
        _ name: String,
        image: ImageReference? = nil,
        colorSeed: String? = nil,
        verifications: [VerificationKind] = [],
        highlight: Highlight? = nil,
        presence: Presence = .hidden,
        subtitle: Text? = nil,
        accessibilityHint: Text? = nil,
        action: (() -> Void)? = nil
    ) {
        self.name = name
        self.image = image
        self.colorSeed = colorSeed
        self.verifications = verifications
        self.highlight = highlight
        self.presence = presence
        self.subtitle = subtitle
        self.accessibilityHint = accessibilityHint
        self.action = action
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The title.
    public var body: some View {
        let isTappable = action != nil
        let accessibility = PersonTitleLook.accessibility(name: name, hint: accessibilityHint, isTappable: isTappable)
        if isTappable {
            Button(action: tap) {
                content.contentShape(.rect)
            }
            .buttonStyle(MarkButtonStyle(focusShape: .rectangle))
            .viewAccessibility(accessibility) { (_: PersonTitleLook.Action) in
                tap()
            }
        } else {
            content
                .viewAccessibility(accessibility)
        }
    }

    /// What a tap, or VoiceOver's activation, does: writes it, then runs `action`.
    private func tap() {
        guard let action else { return }
        PersonTitleLook.tap(events: PersonTitleEvents(log: log), action: action)
    }

    private var content: some View {
        let metrics = PersonTitleMetrics(theme.components.personTitle, in: theme)
        return HStack(spacing: metrics.spacing) {
            Avatar(name, colorSeed: colorSeed, size: metrics.avatarSize)
                .photo(image)
                .environment(\.avatarsNamedAround, true)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                    Text(verbatim: name)
                        .textRole(.headline)
                        .lineLimit(1)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    NameMarks(verifications, highlight: highlight)
                }
                if let line = PersonTitleLook.line(presence: presence, subtitle: subtitle) {
                    PersonTitleLine(line: line)
                        .lineLimit(1)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .textMarkRoom(.vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .dynamicTypeSize(...PersonTitleLook.largestTextSize)
    }
}

/// The line under the name.
private struct PersonTitleLine: View {
    let line: PersonTitleLook.Line

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        switch line {
        case .composing:
            words.foregroundStyle(theme.palette[.accent].text).textRole(.secondary)
        case .lastSeen(let date):
            TimestampText(date, style: .lastSeen).textRole(.secondary)
        case .subtitle, .online, .recentlyActive:
            words.textRole(.secondary)
        }
    }

    @ViewBuilder private var words: some View {
        if case .subtitle(let text) = line {
            text
        } else if let words = PersonTitleLook.kitWords(of: line) {
            Text(words)
        }
    }
}

/// What the title shows under the name, how it reads, and what a tap does.
enum PersonTitleLook {
    /// What the line under the name says.
    enum Line: Equatable {
        /// The person is composing something of this kind.
        case composing(Presence.Composing)
        /// The app's own line.
        case subtitle(Text)
        /// The person is using the app now.
        case online
        /// The person was active a short while ago.
        case recentlyActive
        /// The person was last seen then.
        case lastSeen(Date)
    }

    /// The line under the name: what the person composes, else the app's line, else their presence in words; nil
    /// where there's nothing to say.
    static func line(presence: Presence, subtitle: Text?) -> Line? {
        if case .composing(let kind) = presence {
            return .composing(kind)
        }
        if let subtitle {
            return .subtitle(subtitle)
        }
        return switch presence {
        case .hidden, .composing: nil
        case .online: .online
        case .recentlyActive: .recentlyActive
        case .lastSeen(let date): .lastSeen(date)
        }
    }

    /// The kit's words for `line`; nil for the app's own words and for a time, which a timestamp says.
    static func kitWords(of line: Line) -> LocalizedStringResource? {
        switch line {
        case .composing(let kind): ThreadRowLook.composingWords(kind)
        case .online: KitWords.online
        case .recentlyActive: activeTodayWords
        case .subtitle, .lastSeen: nil
        }
    }

    /// "Active today": what the line says of a person active a short while ago.
    static var activeTodayWords: LocalizedStringResource {
        LocalizedStringResource(
            "Active today",
            bundle: #bundle,
            comment: """
                Under a person's name at the top of a conversation or their profile: they used the app earlier today, \
                without saying when.
                """
        )
    }

    /// What VoiceOver asks of a title with an action: activating it runs the action, as a tap does.
    enum Action: Hashable, Sendable {
        case tap
    }

    /// The largest text size the title draws at, the largest of the standard sizes: the navigation bar it sits in
    /// doesn't grow with the text, so at the accessibility sizes, where a long press shows it large, it stays so.
    static let largestTextSize = DynamicTypeSize.xxxLarge

    /// What VoiceOver hears of the title of `name`: one element, the name then the line, that a long press shows large.
    /// Where `isTappable`, activating it runs the title's tap, VoiceOver reads the app's `hint` after it, and Voice
    /// Control answers to the name alone, which stays as the line changes.
    static func accessibility(name: String, hint: Text?, isTappable: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .combined,
            hint: isTappable ? hint.map { ViewAccessibility.Words.given($0) } : nil,
            activation: isTappable ? ViewAccessibility.ActionValue(Action.tap) : nil,
            inputLabels: isTappable ? [.given(Text(verbatim: name))] : [],
            showsLargeContentViewer: true
        )
    }

    /// What a tap does: writes it, then runs `action`.
    static func tap(events: PersonTitleEvents, action: () -> Void) {
        events.tapped()
        action()
    }
}

/// The lengths and size a person's title is drawn with, from its tokens over the theme.
struct PersonTitleMetrics: Hashable {
    /// The size of the avatar.
    let avatarSize: Avatar.Size
    /// The space between the avatar and the words.
    let spacing: CGFloat

    /// The metrics of a person's title with `tokens` in `theme`.
    init(_ tokens: PersonTitleTokens, in theme: ResolvedTheme) {
        avatarSize = tokens.avatarSize ?? .small
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}

/// What the title writes to the log, under "ui.person-title": a tap. Never the name or the line.
struct PersonTitleEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.person-title"

    /// Events written to `log`, under the title's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the title.
    func tapped() {
        log.info("tapped")
    }
}

#Preview("Person title") {
    ThemesPreview {
        VStack(alignment: .leading) {
            PersonTitle("Ada Lovelace", presence: .online, accessibilityHint: Text(verbatim: "Shows contact info")) {}
            PersonTitle("Ada Lovelace", presence: .composing(.audio)) {}
            PersonTitle("Grace Hopper", presence: .lastSeen(.now.addingTimeInterval(-3_600)))
            PersonTitle("Design team", subtitle: Text(verbatim: "Ada, Grace, Alan"))
        }
    }
}
