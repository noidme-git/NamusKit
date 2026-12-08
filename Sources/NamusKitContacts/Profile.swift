import Foundation

/// What someone shares about themselves with the people they invite, ask and accept: the name they go by, and data of
/// the app's own, such as where to reach them.
///
/// Names come from other people, so every name is cleaned whenever it's set, before anything shows it: whitespace
/// becomes single spaces and is trimmed, characters that hide or reorder the text around them go, a letter keeps at
/// most four combining marks, and a name longer than ``maximumNameLength`` characters is cut. A name with nothing left
/// is nil.
///
/// ```swift
/// let profile = Profile(name: "  Ada \u{202E}Lovelace ", appData: mailboxAddress)
/// profile.name // "Ada Lovelace"
/// ```
public struct Profile: Sendable, Hashable {
    /// The most characters a name keeps; longer names are cut. A name is also cut to 256 bytes of UTF-8, so long emoji
    /// sequences can't make it large.
    public static let maximumNameLength = NameCleaning.maximumCharacterCount

    /// The most bytes of app data invites and messages carry. Making an invite, or giving a ``ContactStore`` a profile,
    /// with more throws ``ContactsError/appDataTooLong``.
    public static let maximumAppDataLength = 1_024

    /// The name they go by, cleaned; nil when they gave none.
    public var name: String? {
        didSet { name = NameCleaning.clean(name) }
    }

    /// Data of the app's own that travels with the profile, such as an address to reach its owner at; nil for none.
    ///
    /// The kit carries it, signed with the rest of an invite or message, and never reads it: treat what arrives as the
    /// sender's word. Keep it small, as invites carry it in links and QR codes. Empty data is nil.
    public var appData: Data? {
        didSet {
            if appData?.isEmpty == true { appData = nil }
        }
    }

    /// Creates a profile, cleaning the name.
    public init(name: String? = nil, appData: Data? = nil) {
        self.name = NameCleaning.clean(name)
        self.appData = appData?.isEmpty == true ? nil : appData
    }

    /// Throws ``ContactsError/appDataTooLong`` if the profile can't travel in an invite or a message.
    func checkShareable() throws(ContactsError) {
        if let appData, appData.count > Self.maximumAppDataLength {
            throw .appDataTooLong
        }
    }
}
