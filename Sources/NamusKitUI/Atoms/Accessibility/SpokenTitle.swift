import Foundation

/// A title VoiceOver can speak in an announcement, without moving to where it's drawn: a string as it is, or a
/// resource resolved in the view's locale. Banners, toasts and typing indicators keep the words they were given as
/// one, and fields announce their own words through it.
///
/// Pure value code: it writes nothing to the log.
///
/// A view titled by a `LocalizedStringKey` or a `Text` keeps no `SpokenTitle`, since the kit can't read those words
/// back; it moves VoiceOver to its words instead, or announces the kit's own words for what happened. Two titles are
/// the same where their words are, so a part can tell new words from the same ones made again.
enum SpokenTitle: Sendable, Equatable {
    /// A string shown as it is.
    case plain(String)
    /// A localized string resource.
    case resource(LocalizedStringResource)

    /// The words, in `locale`.
    func resolved(in locale: Locale) -> String {
        switch self {
        case .plain(let words):
            return words
        case .resource(var resource):
            resource.locale = locale
            return String(localized: resource)
        }
    }
}
