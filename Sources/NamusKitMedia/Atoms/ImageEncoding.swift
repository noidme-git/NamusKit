import Foundation
import UniformTypeIdentifiers

/// A file format for still images.
public enum ImageFormat: Sendable, Hashable, CaseIterable {
    /// JPEG: readable everywhere.
    case jpeg
    /// HEIC: about half the size of a JPEG of the same quality, readable on Apple's systems and most phones.
    case heic

    /// The format's uniform type.
    public var contentType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .heic: .heic
        }
    }

    /// The format's MIME type, such as "image/jpeg".
    public var mimeType: String {
        switch self {
        case .jpeg: "image/jpeg"
        case .heic: "image/heic"
        }
    }
}

/// How a still image is written: its format, and how much detail it keeps.
public struct ImageEncoding: Sendable, Hashable {
    /// The file format.
    public var format: ImageFormat
    /// How much detail to keep, from 0 (the smallest file) to 1 (the most detail). A value outside 0...1 is clamped
    /// to it.
    public var quality: Double {
        didSet { quality = Self.clamped(quality) }
    }

    /// An encoding as `format` at `quality`, which is clamped to 0...1.
    public init(format: ImageFormat, quality: Double) {
        self.format = format
        self.quality = Self.clamped(quality)
    }

    /// `quality` within 0...1; zero for a value that isn't a number.
    private static func clamped(_ quality: Double) -> Double {
        quality.isNaN ? 0 : min(1, max(0, quality))
    }

    /// JPEG at `quality`.
    public static func jpeg(quality: Double = 0.8) -> ImageEncoding {
        ImageEncoding(format: .jpeg, quality: quality)
    }

    /// HEIC at `quality`.
    public static func heic(quality: Double = 0.7) -> ImageEncoding {
        ImageEncoding(format: .heic, quality: quality)
    }
}

/// An image written in a file format, ready to save or send.
public struct EncodedImage: Sendable, Hashable {
    /// The file's bytes.
    public var data: Data
    /// The format they're written in.
    public var format: ImageFormat
    /// The picture's size, upright.
    public var pixelSize: PixelSize

    /// An image whose bytes are `data`, written as `format`, of `pixelSize`.
    public init(data: Data, format: ImageFormat, pixelSize: PixelSize) {
        self.data = data
        self.format = format
        self.pixelSize = pixelSize
    }
}

/// Which of a photo's metadata a prepared copy keeps: the camera, the time, the place, captions.
///
/// Whichever is chosen, the picture is turned upright and its orientation set to match, and its colour profile is
/// kept, so it looks the same everywhere.
public enum MetadataPolicy: Sendable, Hashable {
    /// Keep none: no place, no camera, no time, no caption. The default, as a shared photo shouldn't say where its
    /// sender lives.
    case removeAll
    /// Keep the camera, the time and the captions, but nothing that says where it was taken: no GPS position, no
    /// place names or location codes, no contact address, and no time-zone offset. Of the IPTC fields, only those
    /// known to name no place are kept.
    case removeLocation
    /// Keep all of it, the place included.
    case keepAll
}

extension ImageFormat {
    /// The format's name, for logs.
    var logName: String {
        switch self {
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        }
    }
}
