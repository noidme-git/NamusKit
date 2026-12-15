import Foundation
import NamusKitCore
@testable import NamusKitLanguage

/// What the tests and the two example projects register, as kits and an app would: a small set of components, two
/// capabilities, two providers and a native screen.
enum TestVocabulary {
    /// The vocabulary every validation test uses unless it needs its own.
    static let standard = Vocabulary(registry: registry())

    /// The registrations, with `extra` added after them.
    static func registry(adding extra: (inout Registry) -> Void = { _ in }) -> Registry {
        var registry = Registry()
        for schema in components { registry.add(schema) }
        for capability in capabilities { registry.add(capability) }
        registry.add(deliveryStatus)
        registry.add(availability)
        for provider in providers { registry.add(provider) }
        registry.add(NativeScreen("camera", parameters: [ParameterDeclaration("purpose", .string)]))
        extra(&registry)
        return registry
    }

    /// A vocabulary of the standard registrations and `extra`.
    static func vocabulary(adding extra: (inout Registry) -> Void) -> Vocabulary {
        Vocabulary(registry: registry(adding: extra))
    }

    // MARK: Components

    static let components: [ComponentSchema] = [
        ComponentSchema("Text", properties: [.value("text", .text, isRequired: true), .constant("role", .string)]),
        ComponentSchema(
            "Button",
            properties: [.value("title", .text, isRequired: true), .constant("style", .string)],
            events: [.tap],
            accessibleName: .required(property: "title")
        ),
        ComponentSchema(
            "IconButton",
            properties: [
                .value("title", .text, isRequired: true), .constant("systemImage", .string, isRequired: true),
                .constant("style", .string)
            ],
            events: [.tap],
            accessibleName: .required(property: "title")
        ),
        ComponentSchema(
            "Icon",
            properties: [.constant("systemImage", .string, isRequired: true), .value("name", .text)],
            accessibleName: .required(property: "name")
        ),
        ComponentSchema("Badge", properties: [.value("count", .integer), .value("fraction", .optional(.number))]),
        ComponentSchema("HStack", properties: stack, acceptsChildren: true),
        ComponentSchema("VStack", properties: stack, acceptsChildren: true),
        ComponentSchema("LazyVStack", properties: stack, acceptsChildren: true),
        ComponentSchema("List", acceptsChildren: true),
        ComponentSchema("ScrollView", properties: [.constant("anchor", .string)], acceptsChildren: true),
        ComponentSchema("Spacer"),
        ComponentSchema("ProgressView", events: [.appear]),
        ComponentSchema(
            "EmptyState",
            properties: [
                .value("title", .text, isRequired: true), .constant("systemImage", .string, isRequired: true),
                .value("description", .text)
            ],
            slots: [ComponentSchema.Slot("actions")]
        ),
        ComponentSchema(
            "ListRow",
            properties: [.value("title", .text, isRequired: true), .value("subtitle", .text)],
            slots: [ComponentSchema.Slot("leading"), ComponentSchema.Slot("trailing")],
            events: [.tap]
        ),
        ComponentSchema(
            "PriceText",
            properties: [.value("price", .money, isRequired: true), .constant("emphasis", .string)]
        ),
        ComponentSchema(
            "OriginalPriceText",
            properties: [.value("price", .money, isRequired: true), .value("caption", .text)]
        ),
        ComponentSchema(
            "Banner",
            properties: [
                .value("title", .text, isRequired: true), .value("message", .text), .constant("systemImage", .string),
                .constant("tone", .string), .binding("isPresented", .bool)
            ]
        ),
        ComponentSchema("ProductImage", properties: [.value("image", .image, isRequired: true)]),
        ComponentSchema("RatingSymbol", properties: [.constant("fill", .number)]),
        ComponentSchema("AvailabilityText", properties: [.value("status", .named("Availability"), isRequired: true)]),
        ComponentSchema(
            "Stepper",
            properties: [
                .value("label", .text, isRequired: true), .binding("value", .integer, isRequired: true),
                .constant("minimum", .integer), .value("maximum", .integer)
            ],
            events: [.change],
            accessibleName: .required(property: "label")
        ),
        ComponentSchema(
            "Avatar",
            properties: [
                .value("name", .text, isRequired: true), .value("colorSeed", .string), .constant("size", .string)
            ]
        ),
        ComponentSchema(
            "TimestampText",
            properties: [.value("date", .date, isRequired: true), .constant("style", .string)]
        ),
        ComponentSchema("DeliveryMark", properties: [.value("status", .named("DeliveryStatus"), isRequired: true)]),
        ComponentSchema(
            "TextField",
            properties: [
                .binding("text", .string, isRequired: true), .value("prompt", .text), .constant("axis", .string),
                .constant("lineLimit", .list(.integer))
            ],
            events: [.submit, .change],
            accessibleName: .required(property: nil)
        ),
        ComponentSchema(
            "Toggle",
            properties: [.value("title", .text, isRequired: true), .binding("isOn", .bool, isRequired: true)],
            events: [.change],
            accessibleName: .required(property: "title")
        )
    ]

    private static let stack: [ComponentSchema.Property] = [
        .constant("spacing", .string), .constant("alignment", .string)
    ]

    // MARK: Capabilities

    static let capabilities: [Capability] = [
        Capability(
            "message.send",
            parameters: [
                ParameterDeclaration("conversationID", .id),
                ParameterDeclaration("text", .string, isSensitive: true)
            ],
            effects: [.communication]
        ) { _ in .null },
        Capability(
            "conversation.markRead",
            parameters: [ParameterDeclaration("conversationID", .id)],
            effects: [.storage],
            trigger: .anyEvent
        ) { _ in .null },
        Capability(
            "purchase.buy",
            parameters: [ParameterDeclaration("productID", .id)],
            result: .bool,
            effects: [.money]
        ) { _ in .bool(true) },
        // A search over a person's notes: its kit states its matches are as sensitive as the query.
        Capability(
            "note.find",
            parameters: [ParameterDeclaration("text", .string, isSensitive: true)],
            result: .string,
            resultSensitivity: .followsArguments,
            effects: [.storage]
        ) { _ in .string("") },
        // A summary of a person's notes, whose registration doesn't say how sensitive it is.
        Capability(
            "note.summary",
            result: .string,
            effects: [.storage]
        ) { _ in .string("") },
        // Whether a note is kept: the kit vouches the answer holds nothing personal.
        Capability(
            "note.check",
            parameters: [ParameterDeclaration("text", .string, isSensitive: true)],
            result: .bool,
            resultSensitivity: .never,
            effects: [.storage]
        ) { _ in .bool(true) },
        // A label for a note, which takes nothing personal.
        Capability(
            "note.tag",
            parameters: [ParameterDeclaration("label", .string)],
            effects: [.storage]
        ) { _ in .null },
        // A contact a person picks, always personal.
        Capability(
            "contact.pick",
            result: .string,
            resultSensitivity: .always,
            effects: [.contacts]
        ) { _ in .string("") }
    ]

    // MARK: Types

    /// Whether a product can be had: a shop's own enumeration, registered with the component that shows it.
    static let availability = EnumerationType(
        "Availability",
        cases: ["inStock", "limited", "outOfStock", "unavailableHere"]
    )

    // MARK: Providers

    /// Where a message is on its way: a messaging kit's own enumeration, registered like any other.
    static let deliveryStatus = EnumerationType(
        "DeliveryStatus",
        cases: ["pending", "sent", "delivered", "read", "failed"]
    )

    static let conversationRow = RecordType("ConversationRow", fields: [
        RecordType.Field("id", .id),
        RecordType.Field("title", .string, isSensitive: true),
        RecordType.Field("colorSeed", .string),
        RecordType.Field("isGroup", .bool),
        RecordType.Field("lastText", .optional(.string), isSensitive: true),
        RecordType.Field("lastDate", .optional(.date)),
        RecordType.Field("lastStatus", .optional(.named("DeliveryStatus"))),
        RecordType.Field("unreadCount", .integer),
        RecordType.Field("isMuted", .bool),
        RecordType.Field("isPinned", .bool)
    ])

    static let messageRow = RecordType("MessageRow", fields: [
        RecordType.Field("id", .id),
        RecordType.Field("text", .string, isSensitive: true),
        RecordType.Field("isOutgoing", .bool),
        RecordType.Field("sentDate", .date),
        RecordType.Field("status", .optional(.named("DeliveryStatus"))),
        RecordType.Field("isEdited", .bool)
    ])

    static let providers: [DataProvider] = [
        DataProvider("messages.conversations", item: conversationRow, isLive: true) { _ in
            AsyncThrowingStream { $0.finish() }
        },
        DataProvider(
            "messages.timeline",
            parameters: [ParameterDeclaration("conversationID", .id)],
            item: messageRow,
            isLive: true,
            isPaged: true
        ) { _ in
            AsyncThrowingStream { $0.finish() }
        }
    ]
}
