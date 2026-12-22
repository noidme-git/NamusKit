import SwiftUI

/// The kit's words for media and cameras: "Flip", which switches between the front and back cameras, as a call's
/// controls and a camera's controls over its preview both say it. Each is declared here once, so it keeps one entry in
/// the kit's catalogue.
extension KitWords {
    /// "Flip": the button that switches between the front and back cameras, in a call and over a camera's preview.
    static var flip: LocalizedStringResource {
        LocalizedStringResource(
            "Flip",
            bundle: #bundle,
            comment: """
                The word under a call's button that switches between the front and back cameras, and VoiceOver's \
                name for it; and VoiceOver's name for the same button over a camera's preview, beside its shutter.
                """
        )
    }
}
