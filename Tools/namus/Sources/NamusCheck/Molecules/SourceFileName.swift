/// A source file's name, as 5.2 reads it: the folder it is in, its file name and its base name.
struct SourceFileName: Sendable {
    /// The folder's path from the project's folder; empty at the top.
    let folder: Substring
    /// The file's name, such as `Product.nms`.
    let fileName: Substring
    /// The file's name without `.nms`, or without `.test.nms` for a test file.
    let base: Substring

    /// The name of the source file at `path`.
    init(path: String) {
        let slash = path.lastIndex(of: "/")
        folder = slash.map { path[..<$0] } ?? ""
        fileName = slash.map { path[path.index(after: $0)...] } ?? path[...]
        let ending = fileName.hasSuffix(".test.nms") ? ".test.nms" : ".nms"
        base = fileName.hasSuffix(ending) ? fileName.dropLast(ending.count) : fileName
    }

    /// The most characters a name has (4.9).
    static let longestName = 48

    /// Whether `text` is a Name of 4.9: 1 to 48 ASCII letters and digits, starting with a letter.
    static func isName(_ text: Substring) -> Bool {
        guard let first = text.unicodeScalars.first, text.unicodeScalars.count <= longestName else { return false }
        return isLetter(first) && text.unicodeScalars.allSatisfy { isLetter($0) || ("0"..."9").contains($0) }
    }

    /// Whether `text` is a LowerName of 4.9: a Name that starts with a lower case letter.
    static func isLowerName(_ text: Substring) -> Bool {
        isName(text) && text.unicodeScalars.first.map { ("a"..."z").contains($0) } == true
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar)
    }
}
