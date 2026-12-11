import Foundation

/// Words the kit can speak to VoiceOver itself, as an announcement: a string as it is, or a resource resolved in the
/// view's locale. Words given as a `LocalizedStringKey` or a `Text` can't be read back, so they have none.
///
/// Pure value code: it writes nothing to the log.
enum SpokenWords {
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
