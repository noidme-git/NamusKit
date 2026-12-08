import Foundation

/// How a ``StubServer`` answers one request: with a status, headers and a body, with a network failure, with a
/// redirect, or not at all; at once, or after a delay on the server's clock.
///
/// ```swift
/// let server = StubServer(responses: [
///     .status(503, headers: ["Retry-After": "2"]),
///     try .json(profile).delayed(by: .milliseconds(300)),
/// ])
/// ```
public struct StubResponse: Sendable {
    /// What the server does once any delay is over.
    enum Outcome: Sendable, Equatable {
        case answer(status: Int, headers: [String: String], body: Data)
        case failure(URLError.Code)
        case redirect(location: URL, status: Int)
        case noAnswer
    }

    let outcome: Outcome

    /// How long the server takes before it answers, measured on its clock from when the request reaches it.
    public private(set) var delay: Duration

    private init(_ outcome: Outcome, delay: Duration = .zero) {
        self.outcome = outcome
        self.delay = delay
    }

    /// An answer with `status`, `headers` and `body`.
    ///
    /// - Parameters:
    ///   - status: The HTTP status code, such as 200 or 503.
    ///   - headers: The answer's header fields.
    ///   - body: The answer's body; empty by default.
    public static func status(_ status: Int, headers: [String: String] = [:], body: Data = Data()) -> StubResponse {
        StubResponse(.answer(status: status, headers: headers, body: body))
    }

    /// An answer whose body is `value` encoded as JSON, with `Content-Type: application/json` unless `headers` set
    /// their own.
    ///
    /// - Parameters:
    ///   - value: What the body holds.
    ///   - status: The HTTP status code; 200 by default.
    ///   - headers: The answer's other header fields.
    ///   - encoder: The encoder that writes the body.
    /// - Throws: What `encoder` throws when `value` can't be encoded.
    public static func json(
        _ value: some Encodable,
        status: Int = 200,
        headers: [String: String] = [:],
        encoder: JSONEncoder = JSONEncoder()
    ) throws -> StubResponse {
        let body = try encoder.encode(value)
        return .status(status, headers: headers.withDefault("application/json", for: "Content-Type"), body: body)
    }

    /// An answer whose body is `text` in UTF-8, with `Content-Type: text/plain; charset=utf-8` unless `headers` set
    /// their own.
    ///
    /// - Parameters:
    ///   - text: What the body holds.
    ///   - status: The HTTP status code; 200 by default.
    ///   - headers: The answer's other header fields.
    public static func text(_ text: String, status: Int = 200, headers: [String: String] = [:]) -> StubResponse {
        let headers = headers.withDefault("text/plain; charset=utf-8", for: "Content-Type")
        return .status(status, headers: headers, body: Data(text.utf8))
    }

    /// No answer: the request fails with `code`, as when the network fails, such as `.notConnectedToInternet` or
    /// `.networkConnectionLost`.
    ///
    /// - Parameter code: The error the request fails with.
    public static func failure(_ code: URLError.Code) -> StubResponse {
        StubResponse(.failure(code))
    }

    /// A redirect to `location`. The session decides whether to follow it, as it would for a real server; a request
    /// it follows to another stub server's URL is answered there.
    ///
    /// - Parameters:
    ///   - location: Where the request is sent next.
    ///   - status: A redirect status: 301, 302, 303, 307 or 308; 302 by default.
    /// - Precondition: `status` is a 3xx status.
    public static func redirect(to location: URL, status: Int = 302) -> StubResponse {
        precondition((300...399).contains(status), "A redirect needs a 3xx status.")
        return StubResponse(.redirect(location: location, status: status))
    }

    /// No answer at all: the request waits until it's cancelled or the session's own timeout ends it, as with a server
    /// that has stopped responding.
    public static var noAnswer: StubResponse {
        StubResponse(.noAnswer)
    }

    /// This response, given after `delay` on the server's clock rather than at once.
    ///
    /// - Parameter delay: How long the server takes before it answers.
    /// - Precondition: `delay` isn't negative.
    public func delayed(by delay: Duration) -> StubResponse {
        precondition(delay >= .zero, "A response can't come before its request.")
        var delayed = self
        delayed.delay = delay
        return delayed
    }
}

extension [String: String] {
    /// These header fields, with `value` under `field` unless one of them already is `field`, matched without regard
    /// to case.
    fileprivate func withDefault(_ value: String, for field: String) -> [String: String] {
        let isSet = keys.contains { $0.caseInsensitiveCompare(field) == .orderedSame }
        guard !isSet else { return self }
        var fields = self
        fields[field] = value
        return fields
    }
}
