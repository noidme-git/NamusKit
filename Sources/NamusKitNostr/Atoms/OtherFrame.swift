import Foundation

/// A message from a relay of a type this kit doesn't read, as ``Relay/otherFrames`` passes it on: its type, and the
/// whole message as the relay sent it, for an app that reads that type itself, such as a relay's own reports.
///
/// It's the relay's own text, checked only to be a JSON array that starts with its type: check it before acting on it,
/// and log only what's known to be safe.
public struct OtherFrame: Sendable, Hashable {
    /// The message's type: the first element of its array.
    public let type: String

    /// The whole message, as the JSON text the relay sent, in UTF-8.
    public let json: Data

    /// Creates a message of `type` whose whole text is `json`, as a relay passes one on.
    public init(type: String, json: Data) {
        self.type = type
        self.json = json
    }
}
