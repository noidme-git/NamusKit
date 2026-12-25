import SwiftUI

/// A list row: something at the leading edge (an avatar, an icon), a title and an optional subtitle, and something
/// at the trailing edge (a time, a badge, a value).
///
/// ```swift
/// ListRow(contact.name, subtitle: Text(contact.status)) {
///     Avatar(contact.name, colorSeed: contact.id)
/// } trailing: {
///     Badge(count: contact.unread)
/// }
/// ListRow("Version", trailing: { Text(appVersion) })
/// ListRow(Text(person.name), subtitle: TimestampText(person.lastPosted))  // a time under the name that stays current
/// ```
///
/// The row is at least ``HitArea/minimumSize`` tall, taller at a comfortable density, with the theme's spacing, and
/// keeps the smallest of it, grown with the text, above and below its content, so the marks Devanagari, Tamil and
/// Telugu draw above and below the line stay inside the row when its words fill it.
/// VoiceOver reads it as one element. The row asks for the title, the subtitle and the trailing content first, then
/// what the leading content says, so the row's name comes first and a state after it, as in "Family, Muted": it gives
/// the leading content a lower sort priority within the row. That's the intended order, not a proven one: the tests
/// check the priority the row applies, but SwiftUI on the Mac builds no accessibility tree for a view off screen, so
/// they can't read the combined label it makes, and need an app on a device for that. An ``Avatar`` at the leading edge
/// is skipped, since the title already says its name, and so is an ``Icon`` without a name, which is decoration;
/// anything else there is read, such as an icon named for a state ("Muted", "Pinned"). That includes a bare
/// `Image(systemName:)`, which VoiceOver reads by its symbol's name, such as "bell slash": give the leading slot an
/// ``Icon`` named for what it means, or one without a name where it's decoration. At accessibility text sizes the
/// trailing content moves under the title, where it has room.
///
/// Because the row is one element, put controls around it rather than in it: a row can be a button's or a toggle's
/// label, as in `Toggle(isOn: $isOn) { ListRow("Wi-Fi") }`.
///
/// The row draws no surface of its own, so it takes the look of what it sits in: a `List`'s rows, or a section of
/// rows that the section draws on `.surface(.card)`.
///
/// It writes nothing to the log: the row's action, or the list's selection, writes what people do. Don't put more than
/// one button in it: VoiceOver reads the row as one element, so give a row's other actions a context menu or swipe
/// actions.
///
/// - Made of: the title and subtitle in text roles in a ``TextMarkStack``, the subtitle a `Text` or the caller's view,
///   such as a ``TimestampText``, with the caller's leading and trailing content, such as an ``Avatar`` and a
///   ``Badge``.
/// - Used by: ``BidHistoryList``, ``PaymentMethodRow``, ``PeoplePicker``, ``VerificationList``, and an app's lists and
///   settings.
public struct ListRow<Leading: View, Subtitle: View, Trailing: View>: View {
    private let title: Text
    private let subtitle: Subtitle?
    private let leading: Leading
    private let trailing: Trailing

    /// Creates a row with a view under its title where a `Text` won't do, such as a ``TimestampText``, which keeps a
    /// time current.
    ///
    /// - Parameters:
    ///   - title: What the row is. A `Text` that sets its own font or colour keeps it.
    ///   - subtitle: A detail under the title, drawn in the secondary text role.
    ///   - leading: An avatar or icon before the title. None by default.
    ///   - trailing: A time, badge or value after the title. None by default.
    public init(
        _ title: Text,
        subtitle: Subtitle,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.init(title: title, subtitle: subtitle, leading: leading(), trailing: trailing())
    }

    /// The row every initialiser makes: `title`, `subtitle` under it where there's one, and the leading and trailing
    /// content.
    private init(title: Text, subtitle: Subtitle?, leading: Leading, trailing: Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.leading = leading
        self.trailing = trailing
    }

    @Environment(\.resolvedTheme) private var theme

    /// The row.
    public var body: some View {
        let spacing = theme.spacing
        let layout = theme.sideBySideLayout(spacing: spacing.medium, stackedSpacing: spacing.xSmall)
        HStack(spacing: spacing.medium) {
            leading
                .environment(\.avatarsNamedAround, true)
                .viewAccessibility(Self.leadingAccessibility)
            layout {
                TextMarkStack(spacing: spacing.xxSmall) {
                    title
                        .textRole(.body)
                    if let subtitle {
                        subtitle
                            .textRole(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
        }
        .textMarkRoom(.vertical)
        .frame(minHeight: theme.density.minimumRowHeight)
        .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of a row: one element, its leading content where it says something the title doesn't,
    /// then its title, subtitle and trailing content in turn.
    nonisolated static var accessibility: ViewAccessibility {
        ViewAccessibility(element: .combined)
    }

    /// What VoiceOver hears of the leading content: what it says, asked for after the row's words, which name the row,
    /// by a lower sort priority within the row's one element.
    nonisolated static var leadingAccessibility: ViewAccessibility {
        ViewAccessibility(sortPriority: -1)
    }
}

extension ListRow where Subtitle == Text {
    /// Creates a row titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        subtitle: Text? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.init(Text(titleKey), subtitle: subtitle, leading: leading, trailing: trailing)
    }

    /// Creates a row titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        subtitle: Text? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.init(Text(titleResource), subtitle: subtitle, leading: leading, trailing: trailing)
    }

    /// Creates a row titled by a string shown as it is, such as a name.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        subtitle: Text? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.init(Text(title), subtitle: subtitle, leading: leading, trailing: trailing)
    }

    /// Creates a row titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the row is. A `Text` that sets its own font or colour keeps it.
    ///   - subtitle: A detail under the title.
    ///   - leading: An avatar or icon before the title. None by default.
    ///   - trailing: A time, badge or value after the title. None by default.
    public init(
        _ title: Text,
        subtitle: Text? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.init(title: title, subtitle: subtitle, leading: leading(), trailing: trailing())
    }
}
