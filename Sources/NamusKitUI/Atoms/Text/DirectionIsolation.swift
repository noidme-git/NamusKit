/// Other people's words, such as a name, set apart from the words around them: wrapped in Unicode's first strong
/// isolate and pop directional isolate, so a name written right to left can't reorder the kit's words around it in a
/// line written left to right, or the other way round, and takes its own direction from its first strong letter.
///
/// ```swift
/// LocalizedStringResource("Contact, \(DirectionIsolation.isolating(name))", bundle: #bundle, comment: "…")
/// ```
///
/// The two marks take no room and aren't read aloud. Isolate a name, or any other words a person wrote, wherever the
/// kit puts them inside its own words, or shows them on their own; never what Voice Control matches, which people say.
/// Pure value code: it writes nothing to the log.
///
/// - Used by: ``SharedContactCard``, for the contact's name in its words and under its picture.
enum DirectionIsolation {
    /// U+2068 FIRST STRONG ISOLATE: the words after it take the direction of their first strong letter, apart from
    /// the words around them.
    static let firstStrongIsolate = "\u{2068}"
    /// U+2069 POP DIRECTIONAL ISOLATE: where the isolated words end.
    static let popDirectionalIsolate = "\u{2069}"

    /// `words`, isolated from the words around them.
    static func isolating(_ words: String) -> String {
        firstStrongIsolate + words + popDirectionalIsolate
    }
}
