import NamusKitCore

extension ReportCatalogue.Reason {
    /// A reason's identifier, as the operator names it: 1 to 128 bytes of UTF-8, compared as it is and never shown.
    /// It's coded as that text.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a reason's identifier from the operator's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
