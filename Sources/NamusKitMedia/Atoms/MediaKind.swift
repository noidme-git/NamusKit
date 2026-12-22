/// What kind of media a ``MediaDescriptor`` describes: a photo, a video or a voice note.
///
/// A kind is a number on the wire, a LEB128 varint like the format's other integers, so a newer app's kind reaches an
/// older one as a value it can store, pass on, or show as "unsupported", instead of a decoding failure. Numbers below
/// 128 are kept for this kit; an app that adds kinds of its own picks numbers from 128 to 255. No kind is past 255: a
/// descriptor that gives one is ``MediaError/malformedData``.
///
/// ```swift
/// extension MediaKind {
///     static let document = MediaKind(rawValue: 128)
/// }
/// ```
public struct MediaKind: RawRepresentable, Sendable, Hashable, CustomStringConvertible {
    /// A still image.
    public static let photo = MediaKind(rawValue: 1)
    /// A moving picture, usually with sound.
    public static let video = MediaKind(rawValue: 2)
    /// A short recording of someone speaking.
    public static let voiceNote = MediaKind(rawValue: 3)

    /// The kind's number on the wire.
    public let rawValue: UInt8

    /// Creates the kind written as `rawValue`.
    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// The kind's name for the kinds this kit defines, such as "photo", and its number for others.
    public var description: String {
        switch self {
        case .photo: "photo"
        case .video: "video"
        case .voiceNote: "voiceNote"
        default: "kind \(rawValue)"
        }
    }
}
