import SwiftUI

/// The families' themes in an app's brand, each built the first time a sample asks for it and kept until the brand
/// changes, so drawing the picker again builds none. Held in the picker's state; it changes nothing SwiftUI watches.
@MainActor
final class ThemeSamples {
    private let build: (Theme.Family, Brand) -> Theme
    private var brand: Brand?
    private var themes: [Theme.Family: Theme] = [:]

    /// Samples whose themes `build` makes: by default, each family's own in the brand.
    init(build: @escaping (Theme.Family, Brand) -> Theme = { family, brand in family.theme(brand: brand) }) {
        self.build = build
    }

    /// `family`'s theme in `brand`: the one built before for that brand, or a new one, kept.
    func theme(of family: Theme.Family, brand: Brand) -> Theme {
        if brand != self.brand {
            self.brand = brand
            themes = [:]
        }
        if let theme = themes[family] {
            return theme
        }
        let theme = build(family, brand)
        themes[family] = theme
        return theme
    }
}
