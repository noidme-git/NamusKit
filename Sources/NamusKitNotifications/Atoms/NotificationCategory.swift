import Foundation

/// A kind of notification, and the actions the person can take on it without opening the app, such as Reply and Mark
/// as Read.
///
/// A notification offers its category's actions when its ``NotificationContent/categoryIdentifier`` names the
/// category. The system keeps one set of categories for the whole app, so collect every category and set them
/// together, once at each launch, with ``Notifier/setCategories(_:)``. Categories are `Identifiable` and `Sendable`, so
/// each part of an app can add its own to a `Registry` at start-up:
///
/// ```swift
/// let reply = NotificationAction(id: "reply", title: "Reply", textInput: .init(buttonTitle: "Send"))
/// let markRead = NotificationAction(id: "mark-read", title: "Mark as Read")
/// registry.add(NotificationCategory(id: "message", actions: [reply, markRead]))
///
/// await notifier.setCategories(registry.entries(of: NotificationCategory.self))
/// ```
public struct NotificationCategory: Sendable, Hashable, Identifiable {
    /// Identifies the category; notifications name it in ``NotificationContent/categoryIdentifier``.
    public var id: String
    /// The actions, in the order they're shown. Actions with the same identifier count once: the last one wins, in
    /// the place of the first.
    public var actions: [NotificationAction]
    /// Whether the app hears when the person dismisses one of these notifications, as a
    /// ``NotificationEvent/dismissed(_:)`` event.
    public var reportsDismissal: Bool
    /// What a notification of this category says in place of its body while the person hides previews, such as
    /// "New message"; nil for the system's own words.
    public var hiddenPreviewsBodyPlaceholder: String?

    /// Creates a category.
    ///
    /// - Parameters:
    ///   - id: Identifies the category.
    ///   - actions: The actions, in the order they're shown.
    ///   - reportsDismissal: Whether the app hears when the person dismisses one of these notifications.
    ///   - hiddenPreviewsBodyPlaceholder: What a notification says in place of its body while previews are hidden.
    public init(
        id: String,
        actions: [NotificationAction] = [],
        reportsDismissal: Bool = false,
        hiddenPreviewsBodyPlaceholder: String? = nil
    ) {
        self.id = id
        self.actions = actions
        self.reportsDismissal = reportsDismissal
        self.hiddenPreviewsBodyPlaceholder = hiddenPreviewsBodyPlaceholder
    }
}

/// Something the person can do with a notification from its banner or the lock screen: tap a button, or type into a
/// text field and send.
///
/// An action needs the device unlocked unless you say otherwise, so whoever picks up a locked device can't act as its
/// owner. Turn ``requiresUnlock`` off only for actions that are safe for anyone holding the device, such as Snooze.
///
/// ```swift
/// let reply = NotificationAction(id: "reply", title: "Reply", systemImage: "arrowshape.turn.up.left",
///                                textInput: .init(buttonTitle: "Send", placeholder: "Message"))
/// let delete = NotificationAction(id: "delete", title: "Delete", isDestructive: true)
/// let open = NotificationAction(id: "open", title: "Show", opensApp: true)
/// ```
public struct NotificationAction: Sendable, Hashable, Identifiable {
    /// A text field the person types into, such as for a reply.
    public struct TextInput: Sendable, Hashable {
        /// The title of the button that sends what was typed, such as "Send".
        public var buttonTitle: String
        /// The text shown in the empty field, such as "Message".
        public var placeholder: String

        /// Creates a text field.
        ///
        /// - Parameters:
        ///   - buttonTitle: The title of the button that sends what was typed.
        ///   - placeholder: The text shown in the empty field.
        public init(buttonTitle: String, placeholder: String = "") {
            self.buttonTitle = buttonTitle
            self.placeholder = placeholder
        }
    }

    /// Identifies the action; ``NotificationEvent/action(_:_:text:)`` events carry it.
    public var id: String
    /// The button's title.
    public var title: String
    /// The name of an SF Symbol shown beside the title, or nil for none.
    public var systemImage: String?
    /// The text field the action opens, or nil for a plain button.
    public var textInput: TextInput?
    /// Whether the action deletes or discards something, which the system shows in red.
    public var isDestructive: Bool
    /// Whether the action brings the app to the foreground. Otherwise the app handles it in the background.
    public var opensApp: Bool
    /// Whether the person must unlock the device before the action runs.
    public var requiresUnlock: Bool

    /// Creates an action.
    ///
    /// - Parameters:
    ///   - id: Identifies the action in the events it causes.
    ///   - title: The button's title.
    ///   - systemImage: The name of an SF Symbol shown beside the title.
    ///   - textInput: The text field the action opens, or nil for a plain button.
    ///   - isDestructive: Whether the action deletes or discards something.
    ///   - opensApp: Whether the action brings the app to the foreground.
    ///   - requiresUnlock: Whether the device must be unlocked first; true unless the action is safe for anyone
    ///     holding the device.
    public init(
        id: String,
        title: String,
        systemImage: String? = nil,
        textInput: TextInput? = nil,
        isDestructive: Bool = false,
        opensApp: Bool = false,
        requiresUnlock: Bool = true
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.textInput = textInput
        self.isDestructive = isDestructive
        self.opensApp = opensApp
        self.requiresUnlock = requiresUnlock
    }
}

extension Array where Element: Identifiable {
    /// The elements with one per identifier: a later element replaces an earlier one with the same identifier, in the
    /// earlier one's place.
    func uniquedByID() -> [Element] {
        var positions: [Element.ID: Int] = [:]
        var unique: [Element] = []
        unique.reserveCapacity(count)
        for element in self {
            if let position = positions[element.id] {
                unique[position] = element
            } else {
                positions[element.id] = unique.count
                unique.append(element)
            }
        }
        return unique
    }
}

extension NotificationCategory {
    /// The category with one action per identifier.
    func uniquingActions() -> NotificationCategory {
        var category = self
        category.actions = actions.uniquedByID()
        return category
    }
}
