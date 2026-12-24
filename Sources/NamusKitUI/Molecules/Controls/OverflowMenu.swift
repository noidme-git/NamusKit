import NamusKitCore
import SwiftUI

/// A button with an ellipsis in a circle that opens a menu of the app's actions, such as Edit, Share and Delete on a
/// row, a card or a header that has more actions than it shows. Its name is "More Actions", unless the app gives its
/// own.
///
/// ```swift
/// OverflowMenu(items: [
///     MenuAction(id: "edit", "Edit", systemImage: "pencil") { edit(photo) },
///     MenuAction(id: "share", "Share", systemImage: "square.and.arrow.up") { share(photo) },
///     MenuAction(id: "delete", "Delete", systemImage: "trash", role: .destructive) { delete(photo) },
/// ])
/// ```
///
/// - States: closed, open.
/// - Interactions: a tap opens the menu; choosing an item runs it.
///
/// The menu shows the items in the order given, each by its title and, given one, its symbol; a destructive item is
/// drawn in the menu's destructive colour. With no items it draws nothing, so there's never a button that opens an
/// empty menu. The look is the kit's, the same as every component's menu of more actions.
///
/// VoiceOver and Voice Control know it as one button, named "More Actions" or the app's name, and its items by their
/// titles. It takes taps over at least ``HitArea/minimumSize``, shows the theme's focus ring, a circle, under a
/// keyboard, mirrors in right-to-left languages, and has no motion.
///
/// It writes to the log under "ui.overflow-menu": at info `menuItemChosen`, with the item's place in the menu, from
/// 0, as `index`. Never an item's words or identifier.
///
/// - Made of: the kit's ellipsis button, a system `Menu`, and a menu button for each ``MenuAction``.
/// - Used by: an app's rows, cards and headers that have more actions than they show.
public struct OverflowMenu: View {
    private let name: ViewAccessibility.Words
    private let items: [MenuAction]

    /// Creates a menu of more actions named "More Actions".
    ///
    /// - Parameter items: The app's actions, in the order the menu shows them.
    public init(items: [MenuAction]) {
        self.init(name: .kit(OverflowMenuLook.nameWords), items: items)
    }

    /// Creates a menu of more actions named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - nameKey: What VoiceOver and Voice Control call its button, such as "Photo actions".
    ///   - items: The app's actions, in the order the menu shows them.
    public init(_ nameKey: LocalizedStringKey, items: [MenuAction]) {
        self.init(Text(nameKey), items: items)
    }

    /// Creates a menu of more actions named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ nameResource: LocalizedStringResource, items: [MenuAction]) {
        self.init(Text(nameResource), items: items)
    }

    /// Creates a menu of more actions named by a string as it is.
    @_disfavoredOverload
    public init<Name: StringProtocol>(_ name: Name, items: [MenuAction]) {
        self.init(Text(name), items: items)
    }

    /// Creates a menu of more actions named by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - name: What VoiceOver and Voice Control call its button, such as "Photo actions".
    ///   - items: The app's actions, in the order the menu shows them.
    public init(_ name: Text, items: [MenuAction]) {
        self.init(name: .given(name), items: items)
    }

    private init(name: ViewAccessibility.Words, items: [MenuAction]) {
        self.name = name
        self.items = items
    }

    @EnvironmentLog private var log

    /// The button that opens the menu, or nothing where there are no items.
    public var body: some View {
        if !items.isEmpty {
            let events = OverflowMenuEvents(log: log)
            OverflowMenuButton(name: name) {
                ForEach(items) { item in
                    MenuActionButton(item: item) {
                        OverflowMenuLook.choose(item.id, in: items, events: events)
                    }
                }
            }
        }
    }
}

/// The button of a menu of more actions behind an ellipsis in a circle: the one place the kit draws that button, so
/// every component's menu of more actions looks, takes taps and shows focus alike.
///
/// The button takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring, a circle, under a
/// keyboard; it has no indicator of its own. Its symbol is decoration, as an ``Icon`` without a name is. It's named
/// More Actions unless the component names it. A component that offers the items as its own actions makes the button
/// part of its element, as ``AddressCard`` does. The component writes what's chosen in it to its own log; the button
/// writes nothing.
///
/// - Made of: a system `Menu` whose label is an ``Icon`` in a ``MarkButtonStyle``.
/// - Used by: ``ActionBar``'s leading actions, ``AddressCard``, ``OverflowMenu`` and ``SafetyMenu``.
struct OverflowMenuButton<Content: View>: View {
    private let name: ViewAccessibility.Words
    private let content: Content

    /// A menu of what `content` builds, such as buttons, behind a button VoiceOver and Voice Control call `name`.
    init(
        name: ViewAccessibility.Words = .kit(OverflowMenuLook.nameWords),
        @ViewBuilder content: () -> Content
    ) {
        self.name = name
        self.content = content()
    }

    var body: some View {
        Menu {
            content
        } label: {
            Icon(systemImage: OverflowMenuLook.symbol)
                .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.circle))
        .menuIndicator(.hidden)
        .viewAccessibility(OverflowMenuLook.accessibility(name: name))
    }
}

/// What a menu of more actions shows on its button, what VoiceOver hears of it, and what choosing an item does.
enum OverflowMenuLook {
    /// The symbol on the button: an ellipsis in a circle, as a menu of more actions shows.
    static let symbol = "ellipsis.circle"

    /// What VoiceOver and Voice Control hear of the button: `name`, More Actions by default, as a button.
    static func accessibility(name: ViewAccessibility.Words = .kit(nameWords)) -> ViewAccessibility {
        ViewAccessibility(label: .words(name))
    }

    /// What choosing the item with the identifier `id` among `items` does: writes its place to `events`, never its
    /// words or identifier, then runs it, through the one place a component runs the app's items (`run(_:chosen:)`).
    @MainActor
    static func choose(_ id: MenuAction.ID, in items: [MenuAction], events: OverflowMenuEvents) {
        items.run(id) { events.menuItemChosen(index: $0) }
    }

    /// "More Actions": what VoiceOver and Voice Control call the button of a menu of more actions.
    static var nameWords: LocalizedStringResource {
        LocalizedStringResource(
            "More Actions",
            bundle: #bundle,
            comment: """
                What VoiceOver and Voice Control call a button with an ellipsis that opens a menu of more actions, \
                such as Edit and Delete on a row, or the actions a bar along the bottom of a screen has no room to \
                show.
                """
        )
    }
}

/// What a menu of more actions writes to the log, under "ui.overflow-menu": the place of each item chosen. Never an
/// item's words or identifier.
struct OverflowMenuEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.overflow-menu"

    /// Events written to `log`, under the menu's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the item at `index` in the menu, counted from 0.
    func menuItemChosen(index: Int) {
        log.info("menuItemChosen index=\(index)")
    }
}
