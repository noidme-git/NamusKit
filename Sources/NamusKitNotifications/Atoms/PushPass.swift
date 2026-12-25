import Foundation

/// A pass that lets its holder have an app's push relay wake this device: sealed so only the relay can read it.
///
/// A device makes one pass for each person it lets reach it, with a ``PushPassBook``, and gives it to them, and may
/// publish one public pass for people it doesn't know, which wakes it with alerts alone. They hand it to the relay with
/// each push. Inside are the device's push tokens, the classes the pass allows and when it was
/// made, sealed to the relay's key, so the holder learns none of them and the relay needs no list of devices.
///
/// A pass carries every class it allows until ``softEndDate``; after that its relay may take it only for the classes
/// it keeps longer, such as calls. A pass book makes each pass again well before then.
public struct PushPass: Sendable, Codable, Equatable {
    /// The pass as the relay reads it: the ID of the relay's key it's sealed to, then the sealed bytes.
    public let sealed: Data
    /// The classes of push the pass allows.
    public let classes: PushClasses
    /// When the pass stops carrying every class it allows.
    public let softEndDate: Date
}
