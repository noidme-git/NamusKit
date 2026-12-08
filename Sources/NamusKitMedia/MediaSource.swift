import Foundation

/// Where a photo's bytes are: in memory, or in a file.
///
/// A file is read only as far as each step needs: its header for its size, and as few pixels as a downscaled copy
/// needs, so prefer ``file(_:)`` for a photo already on disk.
public enum MediaSource: Sendable, Hashable {
    /// Bytes already in memory, such as a photo the system's picker handed over.
    case data(Data)
    /// A file on this device.
    case file(URL)
}
