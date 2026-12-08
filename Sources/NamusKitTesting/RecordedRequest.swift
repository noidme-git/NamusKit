import Foundation
import NamusKitAPI

/// A request as a ``StubServer`` received it.
public struct RecordedRequest: Sendable, Equatable {
    /// The request's method, such as GET or POST.
    public let method: HTTPMethod
    /// The request's full URL, with its query.
    public let url: URL
    /// The request's header fields, as the session handed them over.
    public let headerFields: [String: String]
    /// The request's body; empty when it had none.
    public let body: Data

    /// The request as a server would see it: the session hands a URL protocol the body as a stream, so it's read here.
    init(_ request: URLRequest) {
        method = HTTPMethod(rawValue: request.httpMethod ?? "GET")
        url = request.url ?? URL(filePath: "/")
        headerFields = request.allHTTPHeaderFields ?? [:]
        body = request.httpBody ?? request.httpBodyStream.map(Self.contents(of:)) ?? Data()
    }

    /// The value of the header field named `field`, matched without regard to case, as HTTP matches them; nil when the
    /// request didn't have it.
    ///
    /// - Parameter field: The field's name, such as "Authorization".
    public func value(forHTTPHeaderField field: String) -> String? {
        headerFields.first { $0.key.caseInsensitiveCompare(field) == .orderedSame }?.value
    }

    /// Everything `stream` holds.
    private static func contents(of stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
