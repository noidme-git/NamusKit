/// An HTTP request method, such as `GET` or `POST`.
///
/// The common methods are static members. Make any other method, such as a WebDAV one, from its name with
/// ``init(rawValue:)``. A method the kit doesn't know is treated as neither safe nor idempotent, so it's never retried
/// unless its endpoint says it can be.
public struct HTTPMethod: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    /// The method's name as it goes on the wire, such as `"GET"`. Method names are case-sensitive.
    public let rawValue: String

    /// Creates a method from its name, such as `"PROPFIND"`.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// `GET`: reads a resource.
    public static let get = HTTPMethod(rawValue: "GET")

    /// `HEAD`: reads a resource's headers without its body.
    public static let head = HTTPMethod(rawValue: "HEAD")

    /// `POST`: asks the server to process the request body, often to create something.
    public static let post = HTTPMethod(rawValue: "POST")

    /// `PUT`: replaces a resource with the request body.
    public static let put = HTTPMethod(rawValue: "PUT")

    /// `PATCH`: changes part of a resource.
    public static let patch = HTTPMethod(rawValue: "PATCH")

    /// `DELETE`: removes a resource.
    public static let delete = HTTPMethod(rawValue: "DELETE")

    /// `OPTIONS`: asks which methods and features a resource supports.
    public static let options = HTTPMethod(rawValue: "OPTIONS")

    /// Whether the method only reads, never changing anything on the server (RFC 9110, section 9.2.1).
    ///
    /// An endpoint whose method isn't safe starts as a write (see ``Endpoint/isWrite``), which a ``WriteBudget``
    /// paces.
    public var isSafe: Bool {
        Self.safeNames.contains(rawValue)
    }

    /// Whether sending a request with this method twice has the same effect as sending it once (RFC 9110,
    /// section 9.2.2), so a retry can't do any harm.
    public var isIdempotent: Bool {
        isSafe || Self.idempotentWriteNames.contains(rawValue)
    }

    /// The method's name, such as `"GET"`.
    public var description: String {
        rawValue
    }

    private static let safeNames: Set<String> = ["GET", "HEAD", "OPTIONS", "TRACE"]
    private static let idempotentWriteNames: Set<String> = ["PUT", "DELETE"]
}
