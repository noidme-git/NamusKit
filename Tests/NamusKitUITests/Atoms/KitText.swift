import SwiftUI
@testable import NamusKitUI

extension Text {
    /// The kit's own words for `key`, from its String Catalog, built as the kit's views build the words they show, to
    /// compare with `==`.
    static func kit(_ key: LocalizedStringKey) -> Text {
        Text(key, bundle: .module)
    }
}
