import SwiftUI

/// One of the app's own items in a component's menu, such as an ``OverflowMenu``'s, or after the component's own: such
/// as "Set as default" or "Share" on a saved address. A component with no menu of its own may draw them as its buttons
/// instead, as a ``ProviderCard`` draws "Contact".
///
/// ```swift
/// AddressCard(address, onEdit: edit, onDelete: delete, menuItems: [
///     MenuAction(id: "default", "Set as default", systemImage: "star") { makeDefault(address) },
///     MenuAction(id: "share", "Share", systemImage: "square.and.arrow.up") { share(address) }
/// ])
/// ```
///
/// A component draws the items in the order given, each as a menu button with its title and, given one, its symbol, and
/// offers each as one of VoiceOver's actions under its title, so no one needs the menu; a row with buttons of its own,
/// such as a ``CartRow``, draws each as one more button, which VoiceOver reaches as it does the row's. A destructive
/// `role` draws it in the menu's destructive colour, as the system does. Each item is known by the `id` the app
/// chooses, so a menu whose items change never runs one in place of another; the component's log writes an item's place
/// in the menu, never its identifier or its words.
public struct MenuAction: Identifiable, Sendable {
    /// The app's identifier for the item, unique among the menu's items.
    public let id: String
    /// What the item says.
    let title: Text
    /// The SF Symbol beside the title, or nil for words alone.
    let systemImage: String?
    /// The item's role, such as destructive; nil for a plain item.
    let role: ButtonRole?
    /// What choosing it does.
    let perform: @MainActor () -> Void

    /// Creates a menu item titled by a localized string from the app's main bundle.
    public init(
        id: String,
        _ titleKey: LocalizedStringKey,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        perform: @escaping @MainActor () -> Void
    ) {
        self.init(id: id, Text(titleKey), systemImage: systemImage, role: role, perform: perform)
    }

    /// Creates a menu item titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        id: String,
        _ titleResource: LocalizedStringResource,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        perform: @escaping @MainActor () -> Void
    ) {
        self.init(id: id, Text(titleResource), systemImage: systemImage, role: role, perform: perform)
    }

    /// Creates a menu item titled by a string as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        id: String,
        _ title: Title,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        perform: @escaping @MainActor () -> Void
    ) {
        self.init(id: id, Text(title), systemImage: systemImage, role: role, perform: perform)
    }

    /// Creates a menu item titled by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - id: The app's identifier for the item, unique among the menu's items.
    ///   - title: What the item says, which VoiceOver also offers it under.
    ///   - systemImage: The SF Symbol beside the title; none by default.
    ///   - role: The item's role, such as destructive; none by default.
    ///   - perform: What choosing it does.
    public init(
        id: String,
        _ title: Text,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        perform: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.perform = perform
    }
}

extension Array where Element == MenuAction {
    /// Runs the item with the identifier `id`, once `chosen` has written its place among them; nothing, and nothing
    /// written, where they no longer hold it, so a menu whose items changed never runs one in place of another. The one
    /// place a component runs one of the app's items, whatever its log calls the choice.
    @MainActor
    func run(_ id: MenuAction.ID, chosen: (Int) -> Void) {
        guard let index = firstIndex(where: { $0.id == id }) else { return }
        chosen(index)
        self[index].perform()
    }
}
