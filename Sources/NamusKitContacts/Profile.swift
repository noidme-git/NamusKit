import Foundation

/// What someone shares about themselves with the people they invite, ask and accept: the name they go by, and data of
/// the app's own, such as where to reach them.
///
/// Names come from other people, so every name is cleaned whenever it's set, before anything shows it: whitespace
/// becomes single spaces and is trimmed, characters that hide or reorder the text around them go, a letter keeps at
/// most four combining marks, and a name longer than ``maximumNameLength`` characters is cut. A name with nothing left
/// is nil.
///
/// A profile always fits in an invite or a message: app data longer than ``maximumAppDataLength`` is refused when it's
/// set, so an oversized profile can't exist.
///
/// ```swift
/// let profile = try Profile(name: "  Ada \u{202E}Lovelace ", appData: mailboxAddress)
/// profile.name // "Ada Lovelace"
/// ```
public struct Profile: Sendable, Hashable {
    /// The most characters a name keeps; longer names are cut. A name is also cut to 256 bytes of UTF-8, so long emoji
    /// sequences can't make it large.
    public static let maximumNameLength = NameCleaning.maximumCharacterCount

    /// The most bytes of app data a profile holds, so it fits in invites, links, QR codes and messages.
    public static let maximumAppDataLength = 1_024

    /// The name they go by, cleaned; nil when they gave none.
    public var name: String? {
        didSet { name = NameCleaning.clean(name) }
    }

    /// Data of the app's own that travels with the profile, such as an address to reach its owner at; nil for none.
    /// Change it with ``setAppData(_:)``.
    ///
    /// The kit carries it, signed with the rest of an invite or message, and never reads it: treat what arrives as the
    /// sender's word. Keep it small, as invites carry it in links and QR codes. Empty data is nil.
    public private(set) var appData: Data?

    /// Creates a profile with a name and no app data, cleaning the name.
    public init(name: String? = nil) {
        self.name = NameCleaning.clean(name)
    }

    /// Creates a profile, cleaning the name.
    ///
    /// - Throws: ``ContactsError/appDataTooLong`` if `appData` is longer than ``maximumAppDataLength``.
    public init(name: String?, appData: Data?) throws(ContactsError) {
        self.init(name: name)
        try setAppData(appData)
    }

    /// Creates a profile from fields a reader has already limited to ``maximumAppDataLength`` bytes.
    init(name: String?, checkedAppData appData: Data?) {
        precondition((appData?.count ?? 0) <= Self.maximumAppDataLength, "App data was checked before")
        self.init(name: name)
        self.appData = appData?.isEmpty == true ? nil : appData
    }

    /// Sets the app data; empty data is nil.
    ///
    /// - Throws: ``ContactsError/appDataTooLong`` if `appData` is longer than ``maximumAppDataLength``; the profile
    ///   keeps what it had.
    public mutating func setAppData(_ appData: Data?) throws(ContactsError) {
        if let appData, appData.count > Self.maximumAppDataLength {
            throw .appDataTooLong
        }
        self.appData = appData?.isEmpty == true ? nil : appData
    }
}
