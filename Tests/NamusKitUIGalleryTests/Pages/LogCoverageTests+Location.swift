import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``LocationPicker`` with the app's text in its headings, its addresses and its code, the location turned
    /// off, then chooses an address, locates, opens Settings and ends two checks through the seams its parts call, and
    /// returns what it writes. Its choice group, its field and its headings write their own.
    static func driveLocationPicker(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        let addresses = [
            PostalAddress(id: "home", label: appText, lines: [appText], city: appText, postalCode: appText),
            PostalAddress(id: appText, label: appText, lines: [appText])
        ]
        _ = Stage(
            LocationPicker(words, addresses: addresses, selection: .constant("home"))
                .currentLocation(
                    words,
                    actionTitle: words,
                    status: .denied,
                    isLocating: false,
                    locate: {},
                    openSettings: {}
                )
                .postalCode(words, label: words, text: .constant(appText), actionTitle: words) { _ in
                    .rejected(ValidationMessage(words, reason: .unavailable))
                }
                .frame(width: 360)
                .log(log)
        )
        let events = LocationPickerEvents(log: log)
        let selection = HeldValue<PostalAddress.ID?>(nil)
        LocationPickerLook.choose(appText, in: addresses, selection: selection.binding, events: events)
        LocationPickerLook.locate(isLocating: false, events: events) {}
        LocationPickerLook.openSettings(events: events) {}
        events.postalCodeChecked(.accepted)
        events.postalCodeChecked(.rejected)
        return [
            Written(.warning, "locationDenied status=denied"),
            Written(.info, "addressChosen index=1"),
            Written(.info, "locateTapped"),
            Written(.info, "settingsTapped"),
            Written(.info, "postalCodeChecked result=accepted"),
            Written(.info, "postalCodeChecked result=rejected")
        ]
    }
}
