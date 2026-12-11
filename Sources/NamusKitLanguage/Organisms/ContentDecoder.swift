import Foundation
import NamusKitCore
import NamusKitWire

/// Reads content that came from outside the app, such as an endpoint's response or a socket's message, as a value of
/// the type the app declared for it.
///
/// Content is untrusted. It's held to a byte limit before it's parsed, parsed strictly (a duplicate key, a number a
/// double can't carry, a control character or too deep a nesting refuses it), then rebuilt field by field from the
/// declared type: a field no record declares is dropped, a list item that doesn't fit is dropped and counted, and
/// every string is held to its type's rule. No type exists for a node, a formula, an action or a string key, so a
/// server can change what content says, never what the app does.
///
/// ```swift
/// let decoder = ContentDecoder(app: app, log: log)
/// let product = try decoder.decode(responseBody, as: .named("Product"))
/// ```
public struct ContentDecoder: Sendable {
    private let records: [String: RecordType]
    private let enumerations: [String: EnumerationType]
    private let imageHosts: Set<String>
    private let limits: Limits
    private let log: Log

    /// A decoder of content for `app`'s types, image hosts and the limits it was validated with, noting what it
    /// refuses and drops under "language.content": counts and type names, never a value.
    public init(app: ValidatedApp, log: Log = .disabled) {
        records = app.records
        enumerations = app.enumerations
        imageHosts = Set(app.manifest.imageHosts)
        limits = app.limits
        var log = log
        log.category = "language.content"
        self.log = log
    }

    /// The value of `type` that `data` holds.
    ///
    /// - Parameters:
    ///   - data: The content's bytes.
    ///   - type: The type the app declared for it, such as an endpoint's `response`.
    ///   - maximumBytes: The most bytes it may have, such as an endpoint's `maxResponseBytes`; nil for the limits'
    ///     `responseBytes`.
    /// - Throws: ``LanguageError/contentMismatch`` when the content is too large, isn't strict JSON, or doesn't fit
    ///   `type` at the top. Items deeper down that don't fit are dropped, not thrown.
    public func decode(_ data: Data, as type: ValueType, maximumBytes: Int? = nil) throws(LanguageError) -> Value {
        let maximum = min(maximumBytes ?? limits.responseBytes, limits.declaredResponseBytes)
        guard data.count <= maximum else {
            log.warning("Refused content of \(data.count) bytes; at most \(maximum) are allowed")
            throw .contentMismatch
        }
        let json: JSONValue
        do {
            json = try JSONValue(parsing: data)
        } catch {
            log.warning("Refused content that isn't strict JSON: \(error)")
            throw .contentMismatch
        }
        var reader = ContentReader(records: records, enumerations: enumerations, imageHosts: imageHosts, limits: limits)
        guard let value = reader.read(json, as: type) else {
            log.warning("Refused content that doesn't fit its declared type \(public: type)")
            throw .contentMismatch
        }
        if reader.droppedItems > 0 {
            log.warning("Dropped \(reader.droppedItems) item(s) that didn't fit \(public: type)")
        }
        if reader.droppedFields > 0 {
            log.debug("Dropped \(reader.droppedFields) field(s) no record declares")
        }
        return value
    }
}
