import SwiftUI

extension ProfileSummary {
    /// "Asha, 29": the name to show, as it is, then the age where the app gives one, in the locale's digits, with the
    /// language's comma between them, the kit's one way to put two parts together (``SpokenList``), so the screen and
    /// VoiceOver say the same.
    package var nameAndAge: Text {
        let shownName = Text(verbatim: name)
        guard let age else {
            return shownName
        }
        return SpokenList.joined([shownName, Text(age, format: .number)]) ?? shownName
    }

    /// The photo a small picture of the person shows: the first the person viewing may see. A concealed one never
    /// reaches the screen; where none is visible, the picture keeps its initials.
    var firstVisiblePhoto: ImageReference? {
        for photo in photos {
            if case .visible(_, let image) = photo {
                return image
            }
        }
        return nil
    }
}
