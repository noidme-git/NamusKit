import SwiftUI

/// Where a search by voice is, as the app's speech recognition says, with the app's words for each phase.
///
/// The kit never listens: the app runs speech recognition and passes the phase it's in, and ``VoiceSearchOverlay``
/// draws it. Every phase but ``denied`` carries what the overlay shows for it, in the app's words, since how an app
/// asks people to speak and says what went wrong is its own.
///
/// ```swift
/// let phase: VoiceSearchPhase = recognizer.heard.isEmpty
///     ? .listening(prompt: Text("Say what you're looking for"))
///     : .hearing(transcript: Text(verbatim: recognizer.heard))
/// ```
public enum VoiceSearchPhase: Sendable, Equatable {
    /// Listening, before anything was heard: the app's prompt, such as "Say what you're looking for".
    case listening(prompt: Text)
    /// Hearing speech: what the app recognised so far, as it grows.
    case hearing(transcript: Text)
    /// Searching for what was heard: the app's words, such as "Searching".
    case processing(Text)
    /// Nothing was said before the app stopped listening: the app's words, such as "Didn't catch that".
    case noSpeech(Text)
    /// Speech recognition failed: the app's words, such as "Voice search isn't working right now".
    case failed(Text)
    /// The person hasn't allowed the microphone or speech recognition: the overlay shows the app's own view, such as a
    /// ``PermissionPrompt``.
    case denied

    /// A phase without its words: what the overlay draws and writes to the log.
    enum Kind: String, Sendable, Hashable, CaseIterable {
        case listening
        case hearing
        case processing
        case noSpeech
        case failed
        case denied

        /// Its name in the log.
        var name: String {
            rawValue
        }
    }

    /// The phase without its words.
    var kind: Kind {
        switch self {
        case .listening: .listening
        case .hearing: .hearing
        case .processing: .processing
        case .noSpeech: .noSpeech
        case .failed: .failed
        case .denied: .denied
        }
    }

    /// What the overlay shows for the phase: the app's words, or what it heard; nil while denied, where the app's own
    /// view shows.
    var words: Text? {
        switch self {
        case .listening(let words), .hearing(let words), .processing(let words), .noSpeech(let words),
             .failed(let words):
            words
        case .denied:
            nil
        }
    }
}
