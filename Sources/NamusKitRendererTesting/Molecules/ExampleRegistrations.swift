import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRenderer
import NamusKitUI
import SwiftUI

/// What the language's example apps need registered beside the renderer, as their apps' kits would register it, for
/// the tests in this package: the shop's two components and its enumeration, and the chat's providers and
/// capabilities.
package enum ExampleRegistrations {
    /// What a capability's call does: given the capability's name and its arguments, the result it ends with.
    package typealias Call = @Sendable (String, [Identifier: Value]) async throws -> Value

    /// Whether a product can be had: the shop's own enumeration, registered with the component that shows it.
    package static let availability = EnumerationType(
        "Availability",
        cases: ["inStock", "limited", "outOfStock", "unavailableHere"]
    )

    /// The renderer's components with the shop's own two added: a product's image, drawn as a placeholder (tests load
    /// no images), and its availability, drawn with NamusKitUI's stock status.
    package static func adapters() throws -> ComponentAdapters {
        var adapters = ComponentAdapters()
        try adapters.add(ComponentAdapter(
            ComponentSchema("ProductImage", properties: [.value("image", .image, isRequired: true)])
        ) { node in
            let label: String? = if case .record(let image)? = node.properties["image"],
                                    case .string(let text)? = image["label"] { text } else { nil }
            ImagePlaceholder(.empty, accessibilityLabel: label.map { Text($0) })
        })
        try adapters.add(ComponentAdapter(
            ComponentSchema(
                "AvailabilityText",
                properties: [.value("status", .named("Availability"), isRequired: true)]
            )
        ) { node in
            if let status = StandardValues.stockStatus(node.properties.string("status"), remaining: nil) {
                StockStatusText(status)
            }
        })
        return adapters
    }

    /// The chat's capabilities, each ending as `call` says.
    package static func capabilities(calling call: @escaping Call) -> [NamusKitLanguage.Capability] {
        [
            NamusKitLanguage.Capability(
                "message.send",
                parameters: [
                    ParameterDeclaration("conversationID", .id),
                    ParameterDeclaration("text", .string, isSensitive: true)
                ],
                effects: [.communication]
            ) { invocation in
                try await call("message.send", invocation.arguments)
            },
            NamusKitLanguage.Capability(
                "conversation.markRead",
                parameters: [ParameterDeclaration("conversationID", .id)],
                effects: [.storage],
                trigger: .anyEvent
            ) { invocation in
                try await call("conversation.markRead", invocation.arguments)
            }
        ]
    }

    /// A conversation in the chat's inbox.
    package static let conversationRow = RecordType("ConversationRow", fields: [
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

    /// A message in a conversation.
    package static let messageRow = RecordType("MessageRow", fields: [
        RecordType.Field("id", .id),
        RecordType.Field("text", .string, isSensitive: true),
        RecordType.Field("isOutgoing", .bool),
        RecordType.Field("sentDate", .date),
        RecordType.Field("status", .optional(.named("DeliveryStatus"))),
        RecordType.Field("isEdited", .bool)
    ])

    /// The message providers the chat reads. The renderer asks its own data loader, so their feeds are never read.
    package static let providers: [DataProvider] = [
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

    /// Every registration the examples need, with `adapters`' components and capabilities that end as `call` says.
    package static func registry(adapters: ComponentAdapters, calling call: @escaping Call) -> Registry {
        var registry = Registry()
        adapters.register(into: &registry)
        registry.add(availability)
        for capability in capabilities(calling: call) { registry.add(capability) }
        for provider in providers { registry.add(provider) }
        return registry
    }

    /// The vocabulary the examples are checked against: the renderer's components, the examples' own, and
    /// capabilities that end with null.
    package static func vocabulary() throws -> Vocabulary {
        Vocabulary(registry: registry(adapters: try adapters()) { _, _ in .null })
    }
}
