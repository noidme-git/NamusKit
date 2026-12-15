import NamusKitLanguage

/// The id rule of 8.5.4: a string literal stands as an `id` only when its value is an id of 0.1 §3, whose owner is
/// the 0.1 format's kit: 1 to 128 Unicode scalars, none of them white space.
enum IDRule {
    /// Whether `text` is an id.
    static func isID(_ text: String) -> Bool {
        ContentRules.isValidIdentifier(text, maximumLength: Limits.standard.contentIdentifierLength)
    }
}
