import NamusSyntax
@testable import NamusCheck

/// Checks a project of `files`, each a path and its text, with the vocabulary of the vectors (spec 12.3).
func checked(_ files: [String: String], vocabulary: Vocabulary = .conformance) -> CheckedProject {
    Checker.check(files.map { ProjectFile(path: $0.key, text: $0.value) }, with: vocabulary)
}

/// A diagnostic as the corpus compares it: `N0407 Counter.nms 5:13`, with `the whole file` for one with no span
/// and `#pointer` for one with a pointer.
func written(_ diagnostic: Diagnostic) -> String {
    let location = switch diagnostic.location {
    case .span(let span)?: "\(span.line):\(span.column)"
    case .pointer(let pointer)?: "#\(pointer)"
    case nil: "the whole file"
    }
    return "\(diagnostic.code) \(diagnostic.file) \(location)"
}

/// The first diagnostic of the project of `files`, written as ``written(_:)`` writes it, or nil when it is accepted.
func firstError(_ files: [String: String], vocabulary: Vocabulary = .conformance) -> String? {
    checked(files, vocabulary: vocabulary).firstError.map(written)
}

/// The manifest of the corpus project (spec 8.1, 12.2), which a counter-example of chapter 8 is checked with.
let corpusManifest = String(decoding: CheckVectors.corpus["app.nms"] ?? [], as: UTF8.self)

/// The files of the corpus project (spec 12.2), with `files` added or put in their place.
func withCorpus(_ files: [String: String]) -> [String: String] {
    var project = CheckVectors.corpus.mapValues { String(decoding: $0, as: UTF8.self) }
    project.merge(files) { $1 }
    return project
}
