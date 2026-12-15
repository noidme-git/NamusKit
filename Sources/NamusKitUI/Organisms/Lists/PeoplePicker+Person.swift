import SwiftUI

extension PeoplePicker {
    /// One person who may be chosen: who they are, as the app shows them, the words they're found by, and why they
    /// can't be chosen, where they can't.
    ///
    /// ```swift
    /// PeoplePicker.Person(
    ///     id: contact.id,
    ///     name: contact.name,
    ///     detail: Text(verbatim: contact.about),
    ///     photo: contact.photo,
    ///     searchTerms: [contact.name, contact.nickname]
    /// )
    /// PeoplePicker.Person(id: member.id, name: member.name, disabledReason: Text("Already in the group"))
    /// ```
    public struct Person: Sendable, Equatable, Identifiable {
        /// The person's identifier, unique among the people shown. The kit's logs never write it.
        public var id: String
        /// The name to show, as it is. A `String`, not a `Text`, since the kit makes initials from it where there's
        /// no photo.
        public var name: String
        /// A line about them, under the name, such as their status or why they're suggested; nil for none.
        public var detail: Text?
        /// Their photo, loaded through the app's ``ImageLoader``; nil to show their initials.
        public var photo: ImageReference?
        /// What picks the colour behind their initials: a stable identifier, where names can change. Nil: the name.
        public var colorSeed: String?
        /// The words a person may type to find them: their name, and any others the app knows them by, such as a
        /// nickname or their name in another script. They're matched whatever their case, accents or character
        /// widths, and never shown or written to a log.
        public var searchTerms: [String]
        /// Why they can't be chosen now, in the app's words, such as "Already in the group": shown under them and
        /// read after them. Nil while they can be. Once chosen, they can still be taken out.
        public var disabledReason: Text?

        /// Creates a person who may be chosen.
        ///
        /// - Parameters:
        ///   - id: The person's identifier, unique among the people shown.
        ///   - name: The name to show, as it is.
        ///   - detail: A line about them; none by default.
        ///   - photo: Their photo; none by default, which shows their initials.
        ///   - colorSeed: What picks the colour behind their initials; the name by default.
        ///   - searchTerms: The words they're found by; their name by default.
        ///   - disabledReason: Why they can't be chosen now; none by default, so they can be.
        public init(
            id: String,
            name: String,
            detail: Text? = nil,
            photo: ImageReference? = nil,
            colorSeed: String? = nil,
            searchTerms: [String]? = nil,
            disabledReason: Text? = nil
        ) {
            self.id = id
            self.name = name
            self.detail = detail
            self.photo = photo
            self.colorSeed = colorSeed
            self.searchTerms = searchTerms ?? [name]
            self.disabledReason = disabledReason
        }
    }
}

extension PeoplePicker.Person: SearchableOption {
    /// Whether they can be chosen now: while the app gives no reason they can't.
    var isEnabled: Bool {
        disabledReason == nil
    }

    /// No one stands alone: choosing one person never clears the others.
    var isExclusive: Bool {
        false
    }
}
