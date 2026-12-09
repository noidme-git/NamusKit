import Foundation

/// A WebSocket message: text or binary data, as RFC 6455 defines them.
///
/// A message is whole: a socket hands one over only once all its frames have arrived, and sends one as a unit.
public enum SocketMessage: Sendable, Hashable {
    /// A text message, sent as UTF-8.
    case text(String)

    /// A binary message.
    case binary(Data)

    /// The message's kind, "text" or "binary", for logs: never its content.
    var kind: String {
        switch self {
        case .text: "text"
        case .binary: "binary"
        }
    }
}
