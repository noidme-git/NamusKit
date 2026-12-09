import Foundation

/// Where a still image's bytes are, such as a photo or a video's poster frame: in memory, or in a file.
///
/// A file is read only as far as each step needs: its header for its size, and as few pixels as a downscaled copy
/// needs, so prefer ``file(_:)`` for an image already on disk.
public enum ImageSource: Sendable, Hashable {
    /// Bytes already in memory, such as a photo the system's picker handed over.
    case data(Data)
    /// A file on this device.
    case file(URL)
}

extension ImageSource {
    /// Where the bytes are, without the bytes or the file's name, for logs.
    var logName: String {
        switch self {
        case .data: "memory"
        case .file: "a file"
        }
    }
}
