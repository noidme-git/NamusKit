import Foundation
import Testing
@testable import NamusKitUI

/// The words the kit speaks itself, in an announcement.
struct SpokenTitleTests {
    @Test("A spoken title is the string as it is, or the resource in the view's locale")
    func resolved() {
        #expect(SpokenTitle.plain("Offline").resolved(in: Locale(identifier: "hi")) == "Offline")
        let resource = LocalizedStringResource("Close", bundle: #bundle)
        #expect(SpokenTitle.resource(resource).resolved(in: Locale(identifier: "en")) == "Close")
    }
}
