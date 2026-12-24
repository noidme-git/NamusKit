import NamusKitTrust
import NamusKitUI
import SwiftUI

extension VerificationKind {
    /// The kind a badge shows for `mark`, saying what its issuer checked.
    ///
    /// A phone number, an email address, an identity, a photo or a purchase shows as the kit's own kind, in the kit's
    /// words. A business, or a kind the issuer names itself, shows as the app's own kind, in the issuer's words, the
    /// mark's `checked`, as they are, with `systemImage`. Its identifier is "business", or "custom:" and the issuer's
    /// name for its kind, so it never takes one of the kit's kinds' identifiers, and a mark never shows as the kit's
    /// `seller`: a mark says what was checked, never that someone sells.
    ///
    /// ```swift
    /// let kind = VerificationKind(mark, systemImage: "checkmark.seal")
    /// ```
    ///
    /// - Parameters:
    ///   - mark: The mark to show.
    ///   - systemImage: The SF Symbol of a mark the kit has no kind of its own for: a business's, or a kind its issuer
    ///     names itself. The kit's own kinds show their own.
    public init(_ mark: VerificationMark, systemImage: String) {
        self = switch mark.kind {
        case .phone: .phone
        case .email: .email
        case .identity: .identity
        case .photo: .photo
        case .purchase: .purchase
        case .business: .custom(id: "business", title: Text(verbatim: mark.checked), systemImage: systemImage)
        case .custom(let name):
            .custom(id: "custom:\(name)", title: Text(verbatim: mark.checked), systemImage: systemImage)
        }
    }
}
