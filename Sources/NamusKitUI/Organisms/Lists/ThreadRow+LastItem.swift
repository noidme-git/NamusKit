import SwiftUI

/// The second line of a conversation's row: what the other person is composing, the draft, or the last item, with
/// what kind it is and its delivery mark; on one line, or two where no subject line sits over it, and wrapping at the
/// accessibility text sizes.
struct ThreadRowPreview: View {
    /// What the row shows.
    let thread: ThreadSummary

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let hasSubject = thread.subject != nil
        let lines = ThreadRowLook.previewLineLimit(hasSubject: hasSubject, stacksContent: theme.stacksContent)
        switch ThreadRowLook.preview(of: thread) {
        case .composing(let kind):
            Text(ThreadRowLook.composingWords(kind))
                .foregroundStyle(theme.palette[.accent].text)
                .textRole(.secondary)
                .lineLimit(lines)
        case .draft(let draft):
            ThreadRowLook.draft(draft)
                .textRole(.secondary)
                .lineLimit(lines)
        case .item(let item):
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                if let status = item.status {
                    DeliveryMark(status)
                }
                if let symbol = item.kind.systemImage {
                    Icon(systemImage: symbol, coloring: .inherited)
                }
                words(of: item)
                    .lineLimit(lines)
                if item.excerpt == nil, let length = item.kind.length {
                    DurationText(length)
                }
            }
            .textRole(.secondary)
            .viewAccessibility(ThreadRowLook.itemAccessibility(item))
        case .nothing:
            EmptyView()
        }
    }

    /// The last item's words, or the word for what it is, after its author where the app names them.
    private func words(of item: ThreadSummary.LastItem) -> Text {
        let words = item.excerpt ?? item.kind.shownWords
        guard let author = item.author else { return words }
        return ThreadRowLook.authored(author, words)
    }
}

/// The conversation's marks at the end of its row's second line: muted, pinned, a mention, and the count, or a dot
/// where the person marked it unread.
struct ThreadRowMarks: View {
    /// What the row shows.
    let thread: ThreadSummary

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xxSmall) {
            if thread.isMuted {
                Icon(systemImage: "bell.slash.fill")
                    .viewAccessibility(ThreadRowLook.mutedAccessibility)
            }
            if thread.isPinned {
                Icon(systemImage: "pin.fill")
                    .viewAccessibility(ThreadRowLook.pinnedAccessibility)
            }
            if thread.mentionsYou {
                Badge(systemImage: "at")
                    .viewAccessibility(ThreadRowLook.mentionAccessibility)
            }
            if let unread = ThreadRowLook.unreadAccessibility(thread) {
                Group {
                    if thread.shownUnreadCount > 0 {
                        Badge(count: thread.shownUnreadCount)
                            .badgeProminence(thread.isMuted ? .decreased : .standard)
                    } else {
                        IndicatorDot()
                    }
                }
                .viewAccessibility(unread)
            }
        }
    }
}
