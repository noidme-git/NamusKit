/// A state a page can be shown in: one of a fixed list, each a moment of the screen worth seeing, such as loading,
/// results, sold out or a failure. The shell's State menu lists every one, and the page draws whichever is chosen
/// from its own sample data.
protocol PageState: CaseIterable, Hashable, Sendable where AllCases == [Self] {
    /// The state the page's gallery sample and its preview start in.
    static var gallery: Self { get }
}

extension PageState {
    /// The state's name in words, as the State menu lists it: `outOfStock` reads "Out of stock".
    var title: String {
        PageNames.words(String(describing: self))
    }
}

/// The pages' names in words, for the menus and lists of the pages' gallery: developer words, shown as they are and
/// never translated, as the gallery's other names are.
enum PageNames {
    /// `name`, a case's name in lower camel case, as words: "payOnDelivery" reads "Pay on delivery".
    static func words(_ name: String) -> String {
        var words = ""
        for character in name {
            if character.isUppercase, !words.isEmpty {
                words.append(" ")
                words.append(contentsOf: character.lowercased())
            } else {
                words.append(character)
            }
        }
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
