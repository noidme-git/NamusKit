import NamusKitUI

extension VerificationKind {
    /// The person's keys, checked by comparing safety numbers or by scanning their invite from their own screen, in
    /// person: the mark of a verified contact, captioned "Safety number verified".
    ///
    /// ```swift
    /// VerificationBadge(.safetyNumber, showsCaption: true)
    /// ```
    public static var safetyNumber: VerificationKind {
        .custom(id: "safety-number", title: Words.safetyNumberVerified, systemImage: "checkmark.seal.fill")
    }
}
