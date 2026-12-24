import Foundation
import NamusKitCore

extension Listing {
    /// A photo of a listing: the backend's copy once it's uploaded, and what VoiceOver reads for it.
    ///
    /// A listing's first photo is its cover.
    public struct Photo: Sendable, Hashable, Codable, Identifiable {
        /// The photo's identifier, made on the device that added it.
        public var id: ID
        /// Where the backend keeps the photo; nil while it's only on this device.
        public var url: URL?
        /// Where the backend keeps a smaller copy of the photo, for grids and lists to load in its place; nil when it
        /// keeps none, so they load ``url``.
        public var thumbnailURL: URL?
        /// What VoiceOver reads for the photo; nil to read the listing's title instead.
        public var caption: String?

        /// Creates a photo.
        ///
        /// - Parameters:
        ///   - id: The photo's identifier.
        ///   - url: Where the backend keeps it; nil while it's only on this device.
        ///   - thumbnailURL: Where the backend keeps a smaller copy of it; nil when it keeps none.
        ///   - caption: What VoiceOver reads for it; nil to read the listing's title.
        public init(id: ID, url: URL? = nil, thumbnailURL: URL? = nil, caption: String? = nil) {
            self.id = id
            self.url = url
            self.thumbnailURL = thumbnailURL
            self.caption = caption
        }
    }
}

extension Listing.Photo {
    /// The photo as a deletion names it: its identifier and where the backend keeps it and its smaller copy, without
    /// the caption, which is the person's words.
    var addresses: Listing.Photo {
        Listing.Photo(id: id, url: url, thumbnailURL: thumbnailURL)
    }

    /// Takes where the backend keeps the photo and its smaller copy from `copy`, the photo as the backend keeps it.
    mutating func takeAddresses(of copy: Listing.Photo) {
        url = copy.url
        thumbnailURL = copy.thumbnailURL
    }
}

extension Listing.Photo {
    /// A photo's identifier, made on the device that adds the photo, so sending it twice uploads one photo: 1 to
    /// 128 bytes of UTF-8, compared as it is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates a new, random identifier, for a photo added on this device.
        public init() {
            self = .random()
        }

        /// Creates a photo's identifier from its text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// A photo's bytes on their way to the backend.
    ///
    /// It's never saved by the kit's values, so it isn't `Codable`: the app prepares the bytes first, removing
    /// their metadata, location included.
    public struct Upload: Sendable, Hashable {
        /// The photo the bytes are of.
        public var id: ID
        /// The encoded image.
        public var data: Data
        /// The image's media type, such as "image/jpeg".
        public var contentType: String

        /// Creates an upload.
        ///
        /// - Parameters:
        ///   - id: The photo the bytes are of.
        ///   - data: The encoded image.
        ///   - contentType: The image's media type, such as "image/jpeg".
        public init(id: ID, data: Data, contentType: String) {
            self.id = id
            self.data = data
            self.contentType = contentType
        }
    }
}
