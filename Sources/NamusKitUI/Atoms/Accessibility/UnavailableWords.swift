import Foundation

/// "Unavailable": the kit's one word for something people can't buy or choose now, such as a price out of stock or a
/// saved address the shop doesn't deliver to. A view writes it under what it marks, or gives it to VoiceOver to read
/// after it, so the state shows by words as well as by a dimmed look.
enum UnavailableWords {
    /// "Unavailable", in the reader's language.
    static var resource: LocalizedStringResource {
        LocalizedStringResource(
            "Unavailable",
            bundle: #bundle,
            comment: """
                Something people can't buy or choose now, such as a price out of stock or a saved address the shop \
                doesn't deliver to; written under it, or read by VoiceOver after it.
                """
        )
    }
}
