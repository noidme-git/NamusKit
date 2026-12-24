import Foundation

/// One call to an HTTP API: what to send, and how to read the answer.
///
/// An endpoint is a plain value. Give each call of your API a static function that makes its endpoint, then pass it
/// to ``APIClient/send(_:priority:)``:
///
/// ```swift
/// extension Endpoint where Response == Profile {
///     static func profile(id: String) -> Endpoint {
///         Endpoint(path: "profiles/\(id)")
///     }
/// }
///
/// let profile = try await client.send(.profile(id: "42"))
/// ```
///
/// The path is a ``RequestPath``: its literal text gives the structure, and `id` stays one segment whatever it holds.
///
/// A `Decodable` response is read as JSON and a `Void` one ignores the body;
/// ``init(method:path:query:headers:body:decode:)`` reads any other format.
public struct Endpoint<Response: Sendable>: Sendable {
    /// The request method.
    public var method: HTTPMethod

    /// The path under the client's base URL: literal text gives its structure, and every interpolated value stays
    /// inside its segment.
    ///
    /// The client percent-encodes it (see ``RequestPath``), and a leading slash still means "under the base URL". A
    /// path with a `.` or `..` segment, or with an empty interpolated value, fails with ``APIError/invalidURL``, so a
    /// request never leaves the base URL's path.
    public var path: RequestPath

    /// The query items, sent in order after the base URL's own.
    ///
    /// Names and values are plain text. The client percent-encodes every character but ASCII letters and digits
    /// and `-._~`, so a `+` arrives as a `+` and never as a space.
    public var query: [URLQueryItem]

    /// Header fields sent with the request.
    ///
    /// Field names are case-insensitive, so give each field in one spelling only.
    public var headers: [String: String]

    /// The request body, or `nil` for none.
    public var body: RequestBody?

    /// Whether sending this request twice has the same effect as sending it once, so retrying it can't do harm.
    ///
    /// It starts as the method's ``HTTPMethod/isIdempotent``: true for `GET`, `HEAD`, `OPTIONS`, `PUT` and `DELETE`.
    /// Set it to `true` for a `POST` the server deduplicates, for example by an idempotency key, so the client
    /// retries it as it retries a `GET`.
    public var isIdempotent: Bool

    /// Whether the request changes something on the server, so the client's ``WriteBudget`` paces it.
    ///
    /// It starts as the opposite of the method's ``HTTPMethod/isSafe``: true for `POST`, `PUT`, `PATCH`, `DELETE` and
    /// any method the kit doesn't know. Set it to `false` for a `POST` that only reads, such as a search or a GraphQL
    /// query, so it goes without waiting for the budget.
    public var isWrite: Bool

    /// How long one attempt may take; `nil` uses the client's timeout.
    ///
    /// The time starts once the attempt has taken its write from the client's ``WriteBudget``, at once for an endpoint
    /// that isn't a write, and runs to the end of the answer: it covers the route, the middleware, and every request
    /// the middleware sends, including a request's wait for the budget when it's sent again.
    public var timeout: Duration?

    /// How this endpoint is retried; `nil` uses the client's policy.
    public var retryPolicy: RetryPolicy?

    /// The most bytes the answer's body may hold; `nil`, the default, uses the client's limit, 4 MiB unless the app
    /// chose another. Set `Int.max` for an answer that may be of any length.
    ///
    /// The client stops reading a body once it's longer than this, so a large or endless answer never fills memory. A
    /// 2xx answer then fails with ``APIError/responseTooLarge``, which isn't retried. Any other answer fails by its
    /// status as usual, its body cut to this length, so the status still decides whether the request is sent again. A
    /// negative limit counts as 0.
    public var maximumResponseBytes: Int?

    /// Whether the client follows a redirect the answer gives, as ``APIClient`` describes: true by default.
    ///
    /// Set it to `false` for a call whose protocol says to ignore redirects, so the server asked is the one that
    /// answers. The client then follows none, even within the origin: the redirect's own answer becomes the request's
    /// answer, and fails with ``APIError/unacceptableStatus(_:body:)`` as any answer outside 2xx does.
    public var followsRedirects: Bool

    /// Reads a 2xx answer's body as the response.
    let decode: @Sendable (Data, HTTPURLResponse) throws -> Response

    /// Creates an endpoint that reads its answer with `decode`.
    ///
    /// - Parameters:
    ///   - method: The request method.
    ///   - path: The path under the client's base URL; interpolated values stay inside their segments.
    ///   - query: The query items, as plain text.
    ///   - headers: Header fields sent with the request.
    ///   - body: The request body, or `nil` for none.
    ///   - decode: Makes the response from a 2xx answer's body and its response, which carries the status and
    ///     headers. An error it throws fails the request with ``APIError/decodingFailed(_:)``.
    public init(
        method: HTTPMethod = .get,
        path: RequestPath,
        query: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: RequestBody? = nil,
        decode: @escaping @Sendable (Data, HTTPURLResponse) throws -> Response
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = headers
        self.body = body
        self.isIdempotent = method.isIdempotent
        self.isWrite = !method.isSafe
        self.timeout = nil
        self.retryPolicy = nil
        self.maximumResponseBytes = nil
        self.followsRedirects = true
        self.decode = decode
    }
}

extension Endpoint where Response: Decodable {
    /// Creates an endpoint whose answer is JSON, decoded as `Response`.
    ///
    /// An endpoint whose `Response` is `Data` gets the answer's body as it came, without decoding it.
    ///
    /// - Parameters:
    ///   - method: The request method.
    ///   - path: The path under the client's base URL; interpolated values stay inside their segments.
    ///   - query: The query items, as plain text.
    ///   - headers: Header fields sent with the request.
    ///   - body: The request body, or `nil` for none.
    ///   - decoder: The decoder to use, for its key and date strategies.
    public init(
        method: HTTPMethod = .get,
        path: RequestPath,
        query: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: RequestBody? = nil,
        decoder: JSONDecoder = JSONDecoder()
    ) {
        self.init(method: method, path: path, query: query, headers: headers, body: body) { data, _ in
            if let raw = data as? Response {
                return raw
            }
            return try decoder.decode(Response.self, from: data)
        }
    }
}

extension Endpoint where Response == Void {
    /// Creates an endpoint whose answer has nothing to read: any 2xx answer completes it.
    ///
    /// - Parameters:
    ///   - method: The request method.
    ///   - path: The path under the client's base URL; interpolated values stay inside their segments.
    ///   - query: The query items, as plain text.
    ///   - headers: Header fields sent with the request.
    ///   - body: The request body, or `nil` for none.
    public init(
        method: HTTPMethod = .get,
        path: RequestPath,
        query: [URLQueryItem] = [],
        headers: [String: String] = [:],
        body: RequestBody? = nil
    ) {
        self.init(method: method, path: path, query: query, headers: headers, body: body) { _, _ in }
    }
}

extension Endpoint {
    /// This endpoint's request under `baseURL`, its body encoded.
    func request(relativeTo baseURL: URL) throws(APIError) -> URLRequest {
        var request = URLRequest(url: try url(relativeTo: baseURL))
        request.httpMethod = method.rawValue
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        if let body {
            do {
                request.httpBody = try body.encode()
            } catch {
                throw .encodingFailed(error)
            }
            if let contentType = body.contentType, request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            }
        }
        return request
    }

    /// This endpoint's URL: its path under `baseURL`'s path, its query after `baseURL`'s own, and no fragment.
    func url(relativeTo baseURL: URL) throws(APIError) -> URL {
        guard path.isValid,
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: true),
              let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty else {
            throw .invalidURL
        }
        let relativePath = path.percentEncoded.drop { $0 == "/" }
        if !relativePath.isEmpty {
            let basePath = components.percentEncodedPath
            let prefix = basePath.hasSuffix("/") ? basePath : basePath + "/"
            components.percentEncodedPath = prefix + relativePath
        }
        if !query.isEmpty {
            let ownQuery = components.percentEncodedQuery.flatMap { $0.isEmpty ? nil : $0 }
            components.percentEncodedQuery = [ownQuery, PercentEncoding.query(query)]
                .compactMap { $0 }
                .joined(separator: "&")
        }
        components.fragment = nil
        guard let url = components.url else {
            throw .invalidURL
        }
        return url
    }
}
