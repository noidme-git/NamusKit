import SwiftUI

/// A list row: something at the leading edge (an avatar, an icon), a title and an optional subtitle, and something
/// at the trailing edge (a time, a badge, a toggle).
///
/// ```swift
/// ListRow(Text(contact.name), subtitle: Text(contact.status)) {
///     Avatar(contact.name, colorSeed: contact.id)
/// } trailing: {
///     Badge(count: contact.unread)
/// }
/// ```
///
/// The row is at least ``HitArea/minimumSize`` tall, and VoiceOver reads it as one element: the title, the subtitle,
/// then the trailing content. The leading content is treated as decoration, since the title already names the row.
/// At accessibility text sizes the trailing content moves under the title, where it has room.
///
/// Because the row is one element, put controls around it rather than in it: a row can be a button's or a toggle's
/// label, as in `Toggle(isOn: $isOn) { ListRow(Text("Wi-Fi")) }`.
///
/// Molecules take `Text` values, so each can be localized, formatted or styled by the caller; a `Text` that sets its
/// own font or colour keeps it.
public struct ListRow<Leading: View, Trailing: View>: View {
    private let title: Text
    private let subtitle: Text?
    private let leading: Leading
    private let trailing: Trailing

    /// Creates a row with content at both edges.
    public init(
        _ title: Text,
        subtitle: Text? = nil,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leading = leading()
        self.trailing = trailing()
    }

    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The row.
    public var body: some View {
        let palette = theme.palette
        let stacksTrailing = dynamicTypeSize.isAccessibilitySize
        let layout = stacksTrailing
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xSmall))
            : AnyLayout(HStackLayout(spacing: Spacing.medium))
        HStack(spacing: Spacing.medium) {
            leading
                .accessibilityHidden(true)
            layout {
                VStack(alignment: .leading, spacing: Spacing.xxSmall) {
                    title
                        .textAppearance(.body, color: palette.primaryText)
                    if let subtitle {
                        subtitle
                            .textAppearance(.subheadline, color: palette.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
        }
        .frame(minHeight: HitArea.minimumSize)
        .accessibilityElement(children: .combine)
    }
}

extension ListRow where Leading == EmptyView, Trailing == EmptyView {
    /// Creates a row with only a title and an optional subtitle.
    public init(_ title: Text, subtitle: Text? = nil) {
        self.init(title, subtitle: subtitle, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension ListRow where Trailing == EmptyView {
    /// Creates a row with content at its leading edge.
    public init(_ title: Text, subtitle: Text? = nil, @ViewBuilder leading: () -> Leading) {
        self.init(title, subtitle: subtitle, leading: leading, trailing: { EmptyView() })
    }
}
