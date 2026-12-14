/// A data file, `data/<id>.namus.json`: the record and enumeration types of content, the endpoints that fetch and
/// send it, and the sources screens read.
///
/// Requests are shapes, never URLs: an endpoint is a method, a path of fixed segments and parameters (each one
/// percent-encoded segment), fixed query keys and a body of fixed keys. There's no header, host or free URL anywhere.
public struct DataDefinition: Hashable, Sendable {
    /// An HTTP method an endpoint uses.
    public enum Method: String, Hashable, Sendable, CaseIterable {
        /// GET.
        case get = "GET"
        /// POST.
        case post = "POST"
        /// PUT.
        case put = "PUT"
        /// PATCH.
        case patch = "PATCH"
        /// DELETE.
        case delete = "DELETE"
    }

    /// One segment of an endpoint's path, or one value of its query.
    public enum Part: Hashable, Sendable {
        /// Fixed text.
        case fixed(String)
        /// A parameter's value, percent-encoded as one segment.
        case parameter(Identifier)
    }

    /// A request the app may make to one of its backends.
    public struct Endpoint: Hashable, Sendable {
        /// The backend.
        public let backend: Identifier
        /// The method.
        public let method: Method
        /// The path after the backend's base URL.
        public let path: [Part]
        /// The parameters, by name.
        public let parameters: [Identifier: ValueType]
        /// The query, by fixed key.
        public let query: [String: Part]
        /// The body's keys and the parameter each takes; sent as canonical JSON.
        public let body: [Identifier: Identifier]
        /// The type of the response.
        public let response: ValueType
        /// Whether the response holds personal data, which decides where `result` may go:
        /// ``Capability/ResultSensitivity-swift.enum/followsArguments`` for an endpoint that says it isn't sensitive,
        /// so its response is sensitive only when the request sent a sensitive value, and
        /// ``Capability/ResultSensitivity-swift.enum/always`` for one that says it is or doesn't say.
        public let responseSensitivity: Capability.ResultSensitivity
        /// The most bytes the response may hold; nil for the standard limit.
        public let maximumResponseBytes: Int?
        /// Whether sending it twice does no more than once; nil for the method's own rule.
        public let isIdempotent: Bool?
        /// How long the request may take, longer than no time, which the validator refuses; nil for the client's
        /// default.
        public let timeout: Duration?

        /// Whether the request writes: any method but GET.
        public var isWrite: Bool { method != .get }
    }

    /// A live connection to a backend.
    public struct Socket: Hashable, Sendable {
        /// The backend.
        public let backend: Identifier
        /// The path after the backend's base URL.
        public let path: [String]
        /// The type of each message.
        public let message: ValueType
    }

    /// Where a source's values come from.
    public enum Origin: Hashable, Sendable {
        /// An endpoint in the same file.
        case endpoint(Identifier)
        /// A data provider a kit or the app registers.
        case provider(QualifiedName)
        /// A socket.
        case socket(Socket)
        /// A JSON file in the bundle, beside the data file, and its type.
        case bundled(file: String, type: ValueType)
    }

    /// Where a source's values are kept between reads.
    public enum Storage: String, Hashable, Sendable, CaseIterable {
        /// In memory only.
        case memory
        /// On disk. Never for a sensitive source.
        case disk
    }

    /// How long a source's values are kept, and where.
    public struct Cache: Hashable, Sendable {
        /// How long a value is fresh, longer than no time, which the validator refuses; nil for the default.
        public let maximumAge: Duration?
        /// Where values are kept; nil for memory.
        public let storage: Storage?
    }

    /// A source of data that screens read.
    public struct Source: Hashable, Sendable {
        /// Where its values come from.
        public let origin: Origin
        /// How its values are kept; nil for no cache.
        public let cache: Cache?
        /// How many items a page holds; nil when the source isn't paged.
        public let pageSize: Int?
        /// Whether its values are personal data, and so sensitive: when the source says so, or its endpoint says its
        /// response is. A value read with a request that sent a sensitive value is sensitive as well, whatever this
        /// says.
        public let isSensitive: Bool
    }

    /// The format the data file is written in.
    public let version: FormatVersion
    /// The data file's identifier, its file name.
    public let id: Identifier
    /// The record types it declares.
    public let records: [RecordType]
    /// The enumeration types it declares.
    public let enumerations: [EnumerationType]
    /// The endpoints, by name.
    public let endpoints: [Identifier: Endpoint]
    /// The sources, by name; screens read them as `<id>.<name>`.
    public let sources: [Identifier: Source]
}
