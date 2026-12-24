/// The kinds of push a pass lets its holder send, as bits an app names for itself.
///
/// The kit names no classes: each app declares its own, and its push relay decides what each bit allows, such as which
/// of the device's tokens a push goes to.
///
/// ```swift
/// extension PushClasses {
///     static let call = PushClasses(rawValue: 1 << 0)
///     static let message = PushClasses(rawValue: 1 << 4)
/// }
///
/// let pass = try await passes.pass(for: audience, classes: [.call, .message])
/// ```
///
/// A pass carries its classes as one byte, so an app has eight bits to name.
public struct PushClasses: OptionSet, Sendable, Hashable, Codable {
    /// The classes' bits, as a pass carries them.
    public let rawValue: UInt8

    /// Creates the classes whose bits are `rawValue`.
    ///
    /// - Parameter rawValue: The bits, one for each class an app names.
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}
