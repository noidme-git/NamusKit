import NamusKitCore
import SwiftUI

/// Where a conversation's timeline is asked to go: the newest item, the first unread, or a given item.
enum ConversationJump<ItemID: Hashable & Sendable>: Hashable, Sendable {
    /// The newest item.
    case newest

    /// The first item people haven't read.
    case unread

    /// A given item, such as the one another quotes.
    case item(ItemID)

    /// What the log is told: the kind of place, never the item.
    var target: ConversationJumpTarget {
        switch self {
        case .newest: .newest
        case .unread: .unread
        case .item: .item
        }
    }

    /// Where the item lands in view: the newest at the foot, the first unread at the top, any other in the middle.
    var anchor: UnitPoint {
        switch self {
        case .newest: .bottom
        case .unread: .top
        case .item: .center
        }
    }
}

/// The kind of place a jump goes to, as the log writes it.
enum ConversationJumpTarget: Sendable, Hashable, CaseIterable {
    /// The newest item.
    case newest

    /// The first unread item.
    case unread

    /// An item the app named.
    case item
}

/// A conversation's rules. Pure value code: it writes nothing to the log.
enum ConversationTemplateLook {
    /// How many bubbles stand for the items while they load.
    static let placeholderItems = 8

    /// Whether the placeholder's bubble at `index` sits on the trailing side: every other one.
    static func placeholderIsTrailing(_ index: Int) -> Bool {
        !index.isMultiple(of: 2)
    }

    /// Where the timeline opens: at `unread` where `items` holds it, else at the foot, the newest.
    static func opening<ItemID: Hashable & Sendable>(unread: ItemID?, in items: [ItemID]) -> ScrollPosition {
        if let unread, items.contains(unread) {
            ScrollPosition(id: unread, anchor: ConversationJump<ItemID>.unread.anchor)
        } else {
            ScrollPosition(idType: ItemID.self, edge: .bottom)
        }
    }

    /// The item `jump` goes to in `items`, oldest first, with `unread` the first unread; nil where there is none.
    static func destination<ItemID: Hashable & Sendable>(
        of jump: ConversationJump<ItemID>,
        in items: [ItemID],
        unread: ItemID?
    ) -> ItemID? {
        let destination: ItemID? = switch jump {
        case .newest: items.last
        case .unread: unread
        case .item(let item): item
        }
        guard let destination, items.contains(destination) else { return nil }
        return destination
    }

    /// Whether people are at the newest: the timeline, `contentHeight` tall, fits the `room` it shows in above the
    /// insets at the bottom, so there's nowhere else to scroll to, wherever a layout on the way to its foot has it; or
    /// its foot is within `tolerance` of `shownBottom`, the bottom of what shows above the insets at the bottom, such
    /// as the composer's and the keyboard's, which the timeline scrolls under and which never count toward the
    /// tolerance.
    static func isAtNewest(shownBottom: CGFloat, contentHeight: CGFloat, room: CGFloat, tolerance: CGFloat) -> Bool {
        contentHeight <= room || shownBottom >= contentHeight - tolerance
    }
}

/// What a conversation template writes to the log, under "ui.conversation-template": the entries every template
/// writes, keeping to the newest, and each jump.
struct ConversationTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.conversation-template"

    let log: Log

    /// Events written to `log`, under the conversation template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// People came back to the newest item, so the timeline keeps to it as items arrive, or left it.
    func keptToNewest(isOn: Bool) {
        log.debug("keptToNewest isOn=\(isOn)")
    }

    /// The timeline scrolled to `target` for the app or a person.
    func jumped(target: ConversationJumpTarget) {
        log.info("jumped target=\(name: target)")
    }
}
