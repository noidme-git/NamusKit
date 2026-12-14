/// One file of a project's folder: its path from the folder, folders joined by `/`, and its bytes.
///
/// A project is its folder's files (spec 8.3): the source files (`.nms`) and the resource files beside them. The
/// check reads no disk: whoever runs it lists the folder and reads the files, hidden ones left out.
public struct ProjectFile: Sendable {
    /// The file's path from the project's folder, such as `screens/Home.nms`.
    public let path: String
    /// The file's bytes, exactly as read.
    public let bytes: [UInt8]

    /// A file of `bytes` at `path`.
    public init(path: String, bytes: [UInt8]) {
        self.path = path
        self.bytes = bytes
    }

    /// A file of `text`'s UTF-8 bytes at `path`.
    public init(path: String, text: String) {
        self.init(path: path, bytes: Array(text.utf8))
    }
}
