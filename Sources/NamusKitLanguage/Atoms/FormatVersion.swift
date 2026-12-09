/// The version of the format a file is written in, `major.minor`, such as `0.1`: the `namus` key every file starts
/// with.
///
/// The version is always read. A file in a version this kit doesn't know is refused, never read under newer meanings;
/// an older one is brought up to date by the ``Migrator`` before it's read. While the major version is 0, any minor
/// version may change meanings, and each change ships with a migration; from 1.0 a minor version only adds.
public struct FormatVersion: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// The format this kit reads and writes.
    public static let current = FormatVersion(major: 0, minor: 1)

    /// The major version.
    public let major: Int
    /// The minor version.
    public let minor: Int

    /// The version `major.minor`.
    public init(major: Int, minor: Int) {
        self.major = major
        self.minor = minor
    }

    /// The version written as `major.minor`, each part one to three digits with no leading zero but a lone `0`; nil
    /// for any other text.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, let major = Self.number(parts[0]), let minor = Self.number(parts[1]) else { return nil }
        self.init(major: major, minor: minor)
    }

    /// The version as `major.minor`.
    public var description: String { "\(major).\(minor)" }

    /// Whether `lhs` is older than `rhs`.
    public static func < (lhs: FormatVersion, rhs: FormatVersion) -> Bool {
        (lhs.major, lhs.minor) < (rhs.major, rhs.minor)
    }

    /// One to three ASCII digits, without a leading zero unless the number is zero.
    private static func number(_ text: Substring) -> Int? {
        let bytes = Array(text.utf8)
        guard (1...3).contains(bytes.count), bytes.allSatisfy(ASCII.isDigit) else { return nil }
        guard bytes.count == 1 || bytes[0] != 0x30 else { return nil }
        return Int(text)
    }

    /// The JSON Schema pattern of the written form.
    static let pattern = "^(0|[1-9][0-9]{0,2})\\.(0|[1-9][0-9]{0,2})$"
}
