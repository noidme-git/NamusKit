import SwiftUI

/// Why what someone typed can't be used, in the app's words, with the kind of problem it is: what a form field shows
/// under its input, tied to it, and what VoiceOver reads as the field's hint.
///
/// The words are the app's and are never logged; the ``Reason`` is the kit's, and is, so an app can see which checks
/// people fail most without learning what they typed.
///
/// ```swift
/// ValidationMessage("Enter a 10-digit number", reason: .format)
/// ValidationMessage(Text("\(name) is taken"), reason: .unavailable)
/// ```
///
/// Words the kit can read back are announced when the message appears, and again when its words or its reason change:
/// a string, a localized string resource, and a string literal, which is a resource looked up in the app's main
/// bundle. Words it can't read back, a `Text` or a `LocalizedStringKey` (passed as a value, or a literal that
/// interpolates a `Text` or an `Image`), have VoiceOver move to the message instead, when it appears or its reason
/// changes.
public struct ValidationMessage: Sendable {
    /// The kind of problem, as the log writes it.
    public enum Reason: Sendable, Hashable, CaseIterable {
        /// Nothing was typed where something is needed.
        case missing
        /// It isn't in the form the field takes, such as an email address without an "@".
        case format
        /// It's shorter than the field takes.
        case tooShort
        /// It's longer than the field takes.
        case tooLong
        /// It doesn't match another field, such as a password typed twice.
        case mismatch
        /// It's fine, but someone else has it, such as a user name.
        case unavailable
        /// Any other problem.
        case other
    }

    /// The words, as shown.
    let text: Text
    /// The words, where the kit can speak them itself.
    let spoken: SpokenTitle?
    /// The kind of problem.
    public let reason: Reason

    /// Creates a message from a localized string key in the app's main bundle, such as one passed on as a value; the
    /// kit can't read its words back. A string literal makes a resource instead.
    @_disfavoredOverload
    public init(_ key: LocalizedStringKey, reason: Reason = .other) {
        self.init(text: Text(key), spoken: nil, reason: reason)
    }

    /// Creates a message from a localized string resource, such as one from a package's own bundle, or from a string
    /// literal, looked up in the app's main bundle.
    public init(_ resource: LocalizedStringResource, reason: Reason = .other) {
        self.init(text: Text(resource), spoken: .resource(resource), reason: reason)
    }

    /// Creates a message from a string shown as it is.
    @_disfavoredOverload
    public init<Words: StringProtocol>(_ words: Words, reason: Reason = .other) {
        self.init(text: Text(words), spoken: .plain(String(words)), reason: reason)
    }

    /// Creates a message from a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - text: What's wrong and how to put it right, in a few words.
    ///   - reason: The kind of problem; ``Reason/other`` by default.
    public init(_ text: Text, reason: Reason = .other) {
        self.init(text: text, spoken: nil, reason: reason)
    }

    private init(text: Text, spoken: SpokenTitle?, reason: Reason) {
        self.text = text
        self.spoken = spoken
        self.reason = reason
    }
}
