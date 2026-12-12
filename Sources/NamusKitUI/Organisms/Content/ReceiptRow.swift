import SwiftUI

/// One line of what happened to something a person sent: "Read 14:05", "Delivered 14:02", or, in a group, a member's
/// face and name and when they read it.
///
/// A status's line leads with its ``DeliveryMark`` and its word, "Sending", "Sent", "Delivered", "Read" or "Not sent";
/// a member's with their ``Avatar`` and name, drawn as it is and kept apart from the words around it, so a name in
/// another script never reorders the line. The time follows at the trailing edge, in the secondary text colour, as a
/// ``TimestampText`` writes it: the time of day unless the app asks for another style, such as ``TimestampText/Style``
/// `.compact` for a list that spans days. At the accessibility text sizes the time goes under the label, so neither is
/// cut short. The label's role, a member's face's size and the spacing come from ``ReceiptRowTokens``.
///
/// ```swift
/// ReceiptRow(.read, date: receipt.readAt)
/// ReceiptRow(.delivered, date: receipt.deliveredAt)
/// ReceiptRow(member: member.name, image: member.photo, colorSeed: member.id, date: member.readAt)
/// ```
///
/// VoiceOver reads it as one element: the label, then the full date and time, "Read, Monday, 30 November 2026 at
/// 2:05 PM". It isn't a control.
///
/// It only draws what it's given, and writes nothing to the log: the code that delivers messages logs their delivery.
///
/// Show ``DeliveryStatus/read`` only when the recipient shares read receipts. Don't use it for another person's
/// messages, which have no status to show.
///
/// - Made of: a ``DeliveryMark`` or an ``Avatar``, the label in a text role, and a ``TimestampText``.
/// - Used by: an app's message info screens: when an item was delivered and read, and by whom in a group.
public struct ReceiptRow: View {
    /// Whose or what receipt a row shows.
    enum Subject: Equatable {
        /// How far the item got.
        case status(DeliveryStatus)
        /// A group member, by their name, photo and colour seed.
        case member(name: String, image: Image?, colorSeed: String?)
    }

    private let subject: Subject
    private let date: Date
    private let style: TimestampText.Style

    /// Creates the line of a status: its mark and word, and when it happened.
    ///
    /// - Parameters:
    ///   - status: How far the item got.
    ///   - date: When it got there.
    ///   - style: How the time is written; the time of day by default.
    public init(_ status: DeliveryStatus, date: Date, style: TimestampText.Style = .time) {
        subject = .status(status)
        self.date = date
        self.style = style
    }

    /// Creates the line of a group member: their face and name, and when they read it or it reached them.
    ///
    /// - Parameters:
    ///   - name: The member's name, drawn as it is.
    ///   - image: Their photo, already loaded; their initials until there is one.
    ///   - colorSeed: What picks their colour; pass a stable identifier when names can change. The name by default.
    ///   - date: When they read it, or it reached them.
    ///   - style: How the time is written; the time of day by default.
    public init(
        member name: String,
        image: Image? = nil,
        colorSeed: String? = nil,
        date: Date,
        style: TimestampText.Style = .time
    ) {
        subject = .member(name: name, image: image, colorSeed: colorSeed)
        self.date = date
        self.style = style
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    /// The row.
    public var body: some View {
        let tokens = theme.components.receiptRow
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        let lines = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: spacing,
            stackedSpacing: theme.spacing.xxSmall
        )
        HStack(spacing: spacing) {
            leading(tokens: tokens)
            lines {
                ReceiptRowLook.label(of: subject)
                    .textRole(tokens.labelRole ?? .body)
                    .textMarkRoom(.vertical)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TimestampText(date, style: style)
                    .textRole(.secondary)
                    .textMarkRoom(.vertical)
            }
        }
        .frame(minHeight: theme.density.minimumRowHeight)
        .viewAccessibility(ReceiptRowLook.accessibility(
            subject: subject,
            date: date,
            calendar: calendar,
            timeZone: timeZone
        ))
    }

    /// The mark of a status, or a member's face.
    @ViewBuilder
    private func leading(tokens: ReceiptRowTokens) -> some View {
        switch subject {
        case .status(let status):
            DeliveryMark(status)
        case .member(let name, let image, let colorSeed):
            Avatar(name, image: image, colorSeed: colorSeed, size: tokens.avatarSize ?? .small)
        }
    }
}

/// What a receipt row says, and what VoiceOver hears of it.
enum ReceiptRowLook {
    /// The row's label: the status's word, or the member's name, kept apart from the words around it.
    static func label(of subject: ReceiptRow.Subject) -> Text {
        switch subject {
        case .status(let status):
            Text(status.spokenName)
        case .member(let name, _, _):
            Text(verbatim: isolated(name))
        }
    }

    /// `name` between Unicode's first-strong isolate and its pop, so a name written right to left, or left to right in
    /// a right-to-left line, keeps its own order and never reorders the words beside it.
    static func isolated(_ name: String) -> String {
        "\u{2068}\(name)\u{2069}"
    }

    /// What VoiceOver hears of a row: one element, its label, the status's word or the member's name, then the full
    /// date and time, read in `calendar` and `timeZone`.
    static func accessibility(
        subject: ReceiptRow.Subject,
        date: Date,
        calendar: Calendar,
        timeZone: TimeZone
    ) -> ViewAccessibility {
        let label: ViewAccessibility.Words = switch subject {
        case .status(let status): .kit(status.spokenName)
        case .member(let name, _, _): .given(Text(verbatim: name))
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(label),
            value: .formatted(date, format: TimestampFormat.spokenStyle(calendar: calendar, timeZone: timeZone))
        )
    }
}

#Preview("Receipt row") {
    ThemesPreview {
        VStack(spacing: 0) {
            ReceiptRow(.read, date: .now)
            ReceiptRow(.delivered, date: .now.addingTimeInterval(-180))
            ReceiptRow(member: "Ada Lovelace", date: .now)
        }
        .frame(width: 280)
    }
}
