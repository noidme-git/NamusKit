import Foundation
import NamusKitCore

extension Message {
    /// A part of a message that the app defines, such as an item it shares: its kind, the version of its payload's
    /// format, and the payload, which the kit carries and keeps without reading. An offer has a part of the kit's
    /// own: see ``Message/Offer``.
    ///
    /// The message's text is its fallback: what an app shows that doesn't know the part's kind or version, such as an
    /// earlier version of the app or of this kit. So a message with a part needs text that isn't blank, and the text
    /// should say what the part does.
    ///
    /// ```swift
    /// let kind = Message.Part.Kind(rawValue: "com.example.item")!
    /// guard let item = Message.Part(kind: kind, version: 1, payload: try encoder.encode(bicycle)) else { return }
    /// try await messenger.send(Message.Body(text: "Shared: a bicycle, 500", part: item), in: chat.id)
    /// ```
    public struct Part: Sendable, Hashable {
        /// The most bytes a part's payload holds: 8 KiB. A part says what the app needs to show it; files go as
        /// attachments.
        public static let maximumPayloadByteCount = 8_192

        /// What the part is.
        public let kind: Kind

        /// The version of the payload's format, from 1: the app moves it on when the format changes, so an app that
        /// knows only earlier versions shows the text instead.
        public let version: Int

        /// What the part holds, in the format its kind and version say.
        public let payload: Data

        /// Creates a part; nil for a version below 1 or above `UInt32.max`, or a payload larger than
        /// ``maximumPayloadByteCount``.
        public init?(kind: Kind, version: Int, payload: Data) {
            guard (1...Int(UInt32.max)).contains(version), payload.count <= Self.maximumPayloadByteCount else {
                return nil
            }
            self.kind = kind
            self.version = version
            self.payload = payload
        }
    }
}

extension Message.Part {
    /// What a part is, as the app names it, such as `com.example.item`: 1 to 64 bytes of UTF-8, with no white
    /// space or control characters. It's coded as its text.
    public struct Kind: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The kind's text.
        public let rawValue: String

        /// Creates a kind from its text; nil for empty text, text longer than 64 bytes of UTF-8, or text with
        /// white space or a control character in it.
        public init?(rawValue: String) {
            guard (1...Self.maximumByteCount).contains(rawValue.utf8.count),
                  !rawValue.unicodeScalars.contains(where: Self.isRefused)
            else { return nil }
            self.rawValue = rawValue
        }

        /// The longest kind, in UTF-8 bytes.
        static let maximumByteCount = 64

        /// Whether a kind can't hold `scalar`: white space, or a control character.
        private static func isRefused(_ scalar: Unicode.Scalar) -> Bool {
            scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
        }
    }
}
