import Foundation

/// The body of a request and its media type, encoded when the request is sent.
///
/// Use ``json(_:encoder:)`` for JSON, ``form(_:)`` for HTML form fields, ``data(_:contentType:)`` for bytes you already
/// have, or ``init(contentType:encode:)`` for any other format.
public struct RequestBody: Sendable {
    /// The media type sent in the `Content-Type` header, unless the endpoint sets that header itself.
    public let contentType: String?

    /// Makes the body's bytes.
    let encode: @Sendable () throws -> Data

    /// Creates a body in any format.
    ///
    /// - Parameters:
    ///   - contentType: The media type for the `Content-Type` header, or `nil` to send none.
    ///   - encode: Makes the body's bytes, once each time the endpoint is sent. An error it throws fails the request
    ///     with ``APIError/encodingFailed(_:)`` before anything is sent.
    public init(contentType: String?, encode: @escaping @Sendable () throws -> Data) {
        self.contentType = contentType
        self.encode = encode
    }

    /// Bytes sent as they are.
    ///
    /// - Parameters:
    ///   - data: The body.
    ///   - contentType: The body's media type.
    public static func data(_ data: Data, contentType: String = "application/octet-stream") -> RequestBody {
        RequestBody(contentType: contentType) { data }
    }

    /// A value encoded as JSON, sent as `application/json`.
    ///
    /// - Parameters:
    ///   - value: The value to encode.
    ///   - encoder: The encoder to use, for its key and date strategies.
    public static func json<Value: Encodable & Sendable>(
        _ value: Value,
        encoder: JSONEncoder = JSONEncoder()
    ) -> RequestBody {
        RequestBody(contentType: "application/json") {
            try encoder.encode(value)
        }
    }

    /// Form fields, sent as `application/x-www-form-urlencoded`, the way a browser sends an HTML form.
    ///
    /// Fields keep their order, and a field without a value is sent with an empty one.
    ///
    /// - Parameter fields: The fields, as names and plain-text values; the kit percent-encodes them.
    public static func form(_ fields: [URLQueryItem]) -> RequestBody {
        RequestBody(contentType: "application/x-www-form-urlencoded") {
            Data(PercentEncoding.form(fields).utf8)
        }
    }
}
