import Foundation
import NamusKitCore

extension TextScreen {
    /// Why a text screen's document, or a screen built in code, is refused: the problem, and the JSON Pointer
    /// (RFC 6901) of the value it's at in the document, such as `/detectors/0/minRun`.
    ///
    /// A log writes it as its problem alone: the path can hold a list's name or a key someone wrote.
    public struct DocumentError: Error, Sendable, Hashable, CustomStringConvertible {
        /// Where the problem is, as a JSON Pointer; empty for the whole document.
        public let path: String
        /// What the problem is.
        public let problem: DocumentProblem

        /// An error for `problem` at `path`.
        public init(path: String, problem: DocumentProblem) {
            self.path = path
            self.problem = problem
        }

        /// The path and the problem, for a person reading the document.
        public var description: String {
            "\(path.isEmpty ? "the document" : path): \(problem.rawValue)"
        }
    }

    /// What's wrong at a path of a text screen's document.
    public enum DocumentProblem: String, Sendable, Hashable, CaseIterable {
        /// The bytes aren't one strict JSON document.
        case malformed
        /// `v` names a newer format than this kit reads.
        case newerVersion
        /// A key the format requires is missing.
        case missingKey
        /// A key the format doesn't have there.
        case unexpectedKey
        /// A value of the wrong kind: not a string, a whole number, an array or an object where one is needed.
        case wrongType
        /// A number outside the range its key allows.
        case outOfRange
        /// An ID, a class or a list's name that isn't lowercase letters and digits in words joined by `.` or `-`.
        case invalidName
        /// A string its key can't take, such as a host that isn't one, or an entry with no words.
        case invalidValue
        /// A detector type the format doesn't have.
        case unknownDetectorType
        /// A detector's ID that an earlier detector has.
        case repeatedID
        /// A list a detector names that the document doesn't hold.
        case unknownList
    }
}

// MARK: - Paths

extension TextScreen {
    /// Where a value is in a text screen's document.
    struct DocumentPath {
        static let root = DocumentPath(tokens: [])

        private let tokens: [String]

        func appending(_ key: String) -> DocumentPath {
            DocumentPath(tokens: tokens + [key])
        }

        func appending(_ index: Int) -> DocumentPath {
            DocumentPath(tokens: tokens + [String(index)])
        }

        /// The path as a JSON Pointer, with `~` and `/` in keys written `~0` and `~1`.
        var pointer: String {
            tokens.map { "/" + $0.replacing("~", with: "~0").replacing("/", with: "~1") }.joined()
        }

        func error(_ problem: DocumentProblem) -> DocumentError {
            DocumentError(path: pointer, problem: problem)
        }
    }
}

extension TextScreen.DocumentError: LoggableError {
    /// The type and the problem, never the path, which can hold a list's name or a key someone wrote.
    public var logDescription: String {
        "TextScreen.DocumentError.\(problem.rawValue)"
    }
}
