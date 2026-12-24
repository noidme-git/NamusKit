import NamusKitUI
import SwiftUI

/// What the samples of choosing where something goes show: saved addresses, the current location and a postal code.
extension InputSampleView {
    /// Two saved addresses, Home chosen, the current location at `status`, and a postal code to check.
    static func locationPicker(status: PermissionStatus) -> some View {
        LocationPicker(
            Text(verbatim: "Saved addresses"),
            addresses: [
                PostalAddress(
                    id: "home",
                    label: "Home",
                    lines: ["12 Lake Road"],
                    city: "Bengaluru",
                    postalCode: "560001",
                    countryCode: "IN"
                ),
                PostalAddress(id: "work", label: "Work", lines: ["4 Hill Street"], city: "Chennai", countryCode: "IN")
            ],
            selection: .constant("home")
        )
        .currentLocation(
            Text(verbatim: "Current location"),
            actionTitle: Text(verbatim: "Use my current location"),
            status: status,
            isLocating: false,
            locate: {},
            openSettings: {}
        )
        .postalCode(
            Text(verbatim: "Or enter a PIN code"),
            label: Text(verbatim: "PIN code"),
            text: .constant(""),
            actionTitle: Text(verbatim: "Check")
        ) { _ in .accepted(Text(verbatim: "Bengaluru")) }
        .frame(width: sectionWidth)
    }
}
