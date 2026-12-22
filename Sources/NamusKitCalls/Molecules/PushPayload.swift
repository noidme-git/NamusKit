import Foundation

/// A VoIP push's payload as the receiver reads it: the dictionary the system decoded from the push, as JSON again.
enum PushPayload {
    /// The JSON of `dictionary`, or nil when it holds something JSON can't: a value other than a string, number,
    /// array, dictionary or null, a key that isn't a string, or a number that isn't finite.
    ///
    /// Encoding such a dictionary raises an Objective-C exception, which Swift can't catch, so it's checked first.
    static func encode(_ dictionary: [AnyHashable: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(dictionary) else { return nil }
        return try? JSONSerialization.data(withJSONObject: dictionary)
    }
}
