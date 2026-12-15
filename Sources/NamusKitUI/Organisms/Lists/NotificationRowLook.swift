import NamusKitCore
import SwiftUI

/// What an entry in a list of what happened does when it's opened or deleted, and what VoiceOver hears of it.
enum NotificationRowLook {
    /// The actions VoiceOver offers on the row.
    enum Action: Hashable, Sendable {
        /// Deletes the entry.
        case delete
    }

    /// What VoiceOver hears of the row's button, beyond what it reads of its parts: "Delete" among its actions where
    /// the entry can be deleted, as a swipe deletes it in a list.
    static func accessibility(canDelete: Bool) -> ViewAccessibility {
        let delete = ViewAccessibility.NamedAction(.kit(KitWords.delete), runs: Action.delete)
        return ViewAccessibility(actions: canDelete ? [delete] : [])
    }

    /// What VoiceOver hears of the unread mark: "Unread", read first among the row's parts, so a person knows before
    /// the sentence which entries are new.
    static let unreadAccessibility = ViewAccessibility(
        element: .ignoringParts,
        label: .words(.kit(unread)),
        sortPriority: 1
    )

    /// What VoiceOver hears of the leading content: nothing, since the sentence names who or what the entry is about.
    static let leadingAccessibility = ViewAccessibility.hidden

    /// "Unread": the state of an entry a person hasn't opened yet.
    static var unread: LocalizedStringResource {
        LocalizedStringResource(
            "Unread",
            bundle: #bundle,
            comment: """
                VoiceOver's word, read first, for an entry in a list of what happened, such as a notification, that \
                the person hasn't opened yet.
                """
        )
    }

    /// Whether the thumbnail sits under the sentence rather than beside it: where the theme stacks content, at
    /// accessibility text sizes, so the sentence keeps the row's width.
    static func stacksThumbnail(in theme: ResolvedTheme) -> Bool {
        theme.stacksContent
    }

    /// What a tap on the row does: writes it, with the entry's identifier redacted, then runs `onOpen`.
    static func open(_ id: String, events: NotificationRowEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }

    /// What deleting the row does, by a swipe or VoiceOver's action: writes it, with the entry's identifier redacted,
    /// then runs `onDelete`.
    static func delete(_ id: String, events: NotificationRowEvents, onDelete: () -> Void) {
        events.deleted(id: id)
        onDelete()
    }
}

/// What an entry in a list of what happened writes to the log, under "ui.notification-row": a person opening it or
/// deleting it, with its identifier redacted. Never its words, who it's about, or when.
struct NotificationRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.notification-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the entry `id`.
    func opened(id: String) {
        log.info("opened id=\(redacted: id)")
    }

    /// A person deleted the entry `id`.
    func deleted(id: String) {
        log.info("deleted id=\(redacted: id)")
    }
}

/// A notification row's sizes where it's drawn: its tokens over the theme's.
struct NotificationRowMetrics: Hashable {
    /// The space between the row's parts.
    let spacing: CGFloat
    /// The side of its square thumbnail.
    let thumbnailSide: CGFloat

    /// The metrics of a row with `tokens` in `theme`.
    init(_ tokens: NotificationRowTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        thumbnailSide = TokenSafety.spacing(
            tokens.thumbnailSide,
            in: theme,
            standard: theme.sizes.controlSide(.extraLarge)
        )
    }
}
