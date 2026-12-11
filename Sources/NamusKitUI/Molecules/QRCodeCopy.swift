import SwiftUI

/// How long a string a code's Copy action puts on the pasteboard stays there.
public enum QRCodeCopy {
    /// Two minutes: long enough to paste it into a message, short enough that it doesn't linger for other apps. iOS
    /// takes it off the pasteboard after that; the Mac's pasteboard has no such limit and keeps it until something
    /// else is copied. It's how long anything the kit copies stays there.
    public static let lifetime: Duration = Pasteboard.lifetime
}

extension EnvironmentValues {
    /// Whether the QR codes below offer a Copy action; they do unless `.qrCodeCopyable(false)` turns it off.
    @Entry var qrCodeCopyable = true
}

extension View {
    /// Sets whether the QR codes in this view offer VoiceOver, Voice Control and Full Keyboard Access a Copy action,
    /// which puts what a code holds on the pasteboard; they do unless you turn it off.
    ///
    /// ```swift
    /// QRCodeImage(pairingLink.absoluteString, label: Text("Pairing code"))
    ///     .qrCodeCopyable(false) // the pairing token shouldn't be pasted around
    /// CodeGroupsText(pairingCode) // read out instead
    /// ```
    ///
    /// Turn it off for a code whose string people shouldn't paste elsewhere, such as a pairing token, and give people
    /// who can't scan it the string another way, such as text they read out.
    ///
    /// - Made of: an environment value the codes below read.
    /// - Used by: an app's pairing screens.
    ///
    /// - Parameter isCopyable: Whether codes offer a Copy action.
    public func qrCodeCopyable(_ isCopyable: Bool) -> some View {
        environment(\.qrCodeCopyable, isCopyable)
    }
}
