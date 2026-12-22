import Foundation

extension Message {
    /// A file a message carries by reference: the message holds what's needed to find and show the file, and a
    /// media kit or the app keeps the file itself.
    public struct Attachment: Sendable, Hashable {
        /// What finds the file, such as a content hash, a key in the app's media store or a download address. The
        /// kit never reads it; whoever keeps the file does.
        public var reference: String

        /// The file's media type, such as `image/jpeg` or `audio/mp4`.
        public var contentType: String

        /// The file's size in bytes, or nil when it isn't known yet.
        public var byteCount: Int?

        /// The file's name to show, or nil.
        public var name: String?

        /// Creates an attachment.
        ///
        /// - Parameters:
        ///   - reference: What finds the file.
        ///   - contentType: The file's media type, such as `image/jpeg`.
        ///   - byteCount: The file's size in bytes, or nil.
        ///   - name: The file's name to show, or nil.
        public init(reference: String, contentType: String, byteCount: Int? = nil, name: String? = nil) {
            self.reference = reference
            self.contentType = contentType
            self.byteCount = byteCount
            self.name = name
        }
    }
}
