import Foundation
import NamusKitLanguage

/// Records of the shop example's sources, as its `Product` type describes them.
package enum ShopContent {
    /// The product `p-1`, with `title` (left out when null) and `rating`.
    package static func product(title: Value = .string("Steel bottle"), rating: Value = .null) -> Value {
        var fields: [String: Value] = [
            "id": .string("p-1"),
            "brand": .string("Brand"),
            "image": .null,
            "price": .money(amount: Decimal(string: "499.00") ?? 0, currencyCode: "INR"),
            "originalPrice": .money(amount: Decimal(string: "599.00") ?? 0, currencyCode: "INR"),
            "rating": rating,
            "stock": .record(["status": .string("inStock"), "remaining": .null, "isAvailable": .bool(true)])
        ]
        fields["title"] = title == .null ? nil : title
        return .record(fields)
    }

    /// Two rows of the product list.
    package static let rows: Value = .list([
        .record(["id": .string("p-1"), "title": .string("Steel bottle"),
                 "price": .money(amount: Decimal(string: "499.00") ?? 0, currencyCode: "INR")]),
        .record(["id": .string("p-2"), "title": .string("Lunch box"),
                 "price": .money(amount: Decimal(string: "0") ?? 0, currencyCode: "INR")])
    ])
}

/// Records of the chat example's providers.
package enum ChatContent {
    /// When the sample messages were sent; tests start the app's clock here, so they read as sent just now.
    package static let sentDate = Date(timeIntervalSince1970: 1_767_225_600)

    /// One conversation, pinned, with two unread messages.
    package static let conversations: Value = .list([
        .record([
            "id": .string("c-1"), "title": .string("Family"), "colorSeed": .string("c-1"), "isGroup": .bool(true),
            "lastText": .string("See you soon"), "lastDate": .date(sentDate),
            "lastStatus": .string("read"), "unreadCount": .integer(2), "isMuted": .bool(false),
            "isPinned": .bool(true)
        ])
    ])

    /// Two messages, one received and one sent.
    package static let timeline: Value = .list([
        .record([
            "id": .string("m-1"), "text": .string("Hello"), "isOutgoing": .bool(false),
            "sentDate": .date(sentDate), "status": .null, "isEdited": .bool(false)
        ]),
        .record([
            "id": .string("m-2"), "text": .string("Hi there"), "isOutgoing": .bool(true),
            "sentDate": .date(sentDate), "status": .string("delivered"), "isEdited": .bool(false)
        ])
    ])
}
