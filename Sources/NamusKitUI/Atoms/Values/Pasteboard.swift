import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Where the kit's views copy a string to, such as a code's Copy action or a copyable coupon: the system's general
/// pasteboard, or a test's.
struct Pasteboard: Sendable {
    /// How long a string the kit copies stays on the pasteboard: two minutes, long enough to paste it into a message or
    /// a form, short enough that it doesn't linger for other apps. iOS takes it off the pasteboard after that; the
    /// Mac's pasteboard has no such limit and keeps it until something else is copied.
    static let lifetime: Duration = .seconds(120)

    /// Puts a string on the pasteboard, in place of what was there.
    let copy: @MainActor @Sendable (String) -> Void

    /// The system's general pasteboard, kept on this device and, on iOS, for ``lifetime``: never synced to the
    /// person's other devices through Universal Clipboard.
    static let system = Pasteboard { string in
        #if os(macOS)
        let pasteboard = NSPasteboard.general
        _ = pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(string, forType: .string)
        #else
        let seconds = TimeInterval(Pasteboard.lifetime.components.seconds)
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: string]],
            options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(seconds)]
        )
        #endif
    }
}

extension EnvironmentValues {
    /// Where the views below copy to: the system's pasteboard, unless a test puts its own.
    @Entry var pasteboard = Pasteboard.system
}
