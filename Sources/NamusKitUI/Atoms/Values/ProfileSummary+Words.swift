import SwiftUI

extension ProfileSummary {
    /// "Asha, 29": the name to show, as it is, then the age where the app gives one, in the locale's digits. Keyed, so
    /// its punctuation can differ from other pairs whose English is the same.
    var nameAndAge: Text {
        guard let age else {
            return Text(verbatim: name)
        }
        return Text(
            "profile-summary.name-age \(Text(verbatim: name)) \(Text(age, format: .number))",
            bundle: #bundle,
            comment: """
                A person's name, then their age in years, as a profile's row or tile shows them, such as Asha, 29.
                """
        )
    }

    /// The photo a small picture of the person shows: the first, where the person viewing may see it. A concealed
    /// first photo shows none, so it never reaches the screen, and the picture keeps its initials.
    var firstVisiblePhoto: ImageReference? {
        guard case .visible(_, let image) = photos.first else {
            return nil
        }
        return image
    }
}
