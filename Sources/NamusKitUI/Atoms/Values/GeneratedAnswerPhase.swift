import SwiftUI

/// Where an answer the app's model writes is, with the app's words for it: what ``GeneratedAnswerCard`` draws.
///
/// The kit never asks a model: the app does, and passes the phase it's in, with the answer's words as they come. The
/// kit never sends the words anywhere or keeps them.
///
/// ```swift
/// let phase: GeneratedAnswerPhase = switch answer.state {
/// case .waiting: .generating
/// case .writing(let words): .streaming(Text(verbatim: words))
/// case .finished(let words): .done(Text(verbatim: words))
/// case .failed: .failed(Text("No answer this time"))
/// }
/// ```
public enum GeneratedAnswerPhase: Sendable, Equatable {
    /// The app asked for an answer and no words have come yet.
    case generating
    /// The answer is coming: its words so far, which grow.
    case streaming(Text)
    /// The answer is whole: its words.
    case done(Text)
    /// No answer came: the app's words for that, such as "No answer this time", or nil to show nothing at all, so
    /// nothing stands above the results in its place.
    case failed(Text?)

    /// A phase without its words: what the card writes to the log.
    enum Kind: String, Sendable, Hashable, CaseIterable {
        case generating
        case streaming
        case done
        case failed

        /// Its name in the log.
        var name: String {
            rawValue
        }
    }

    /// The phase without its words.
    var kind: Kind {
        switch self {
        case .generating: .generating
        case .streaming: .streaming
        case .done: .done
        case .failed: .failed
        }
    }
}
