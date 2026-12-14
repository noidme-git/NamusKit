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

    /// What an endpoint says about whether its response holds personal data, as its `sensitive` key does.
    public enum ResponseMark: Hashable, Sendable {
        /// `"sensitive": false`: a response holds personal data only when its request sent some.
        case plain
        /// `"sensitive": true`: every response holds personal data, wherever it's read.
        case sensitive
        /// No `sensitive` key: `api.send`'s result is treated as personal data, and a source's value is as sensitive
        /// as the source and its request make it.
        case unstated

        /// The mark the `sensitive` key states: `false`, `true`, or nil when there's no key.
        init(sensitive: Bool?) {
            self = switch sensitive {
            case false?: .plain
            case true?: .sensitive
            case nil: .unstated
            }
        }
    }

    /// Where an endpoint's response is read.
    enum ResponseReader: Hashable, Sendable {
        /// As the `result` of `api.send`.
        case send
        /// As the value of a source that reads the endpoint.
        case source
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
        /// What the endpoint says about whether its response holds personal data, which decides where its response
        /// may go.
        public let responseMark: ResponseMark
        /// The most bytes the response may hold; nil for the standard limit.
        public let maximumResponseBytes: Int?
        /// Whether sending it twice does no more than once; nil for the method's own rule.
        public let isIdempotent: Bool?
        /// How long the request may take, longer than no time, which the validator refuses; nil for the client's
        /// default.
        public let timeout: Duration?

        /// Whether the request writes: any method but GET.
        public var isWrite: Bool { method != .get }

        /// Whether a response is personal data where `reader` reads it, given whether its request sent a sensitive
        /// value: the one rule for `api.send`'s result and a source's value. A response is personal data when the
        /// endpoint says it is, or the request sent some. An endpoint that doesn't say gives `api.send` personal data
        /// too, while a source states its own sensitivity, and its value is otherwise as its request made it.
        func isResponseSensitive(sentSensitiveValue: Bool, readBy reader: ResponseReader) -> Bool {
            switch responseMark {
            case .sensitive: true
            case .plain: sentSensitiveValue
            case .unstated: reader == .send || sentSensitiveValue
            }
        }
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
        /// Whether its values are personal data, and so sensitive, whatever a screen asks it with: when the source
        /// says so, or its endpoint says its response is. A screen that asks it with a sensitive value reads a
        /// sensitive value as well, whatever this says: `ValidatedApp.isSensitive(data:on:)` tells each screen's.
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
