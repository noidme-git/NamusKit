import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the people samples writes, as ``duty(of:)`` asks. The edit button on an avatar is an icon button,
    /// which writes its taps.
    static func peopleDuty(of sample: PeopleSample) -> Duty {
        switch sample {
        case .avatarPresence, .avatarPresenceLarge:
            .silent(.avatarPresence)
        case .avatarEditable:
            .writes(.iconButton)
        case .avatarRingSegments, .avatarRingProgress, .avatarDecorated:
            .silent(.avatarRing)
        case .avatarPhoto:
            .writes(.loadedImage)
        case .addressCard, .addressCardSelectable, .addressCardUnavailable:
            .writes(.addressCard)
        case .avatarStack, .avatarStackOverflow:
            .silent(.avatarStack)
        case .peoplePicker:
            .writes(.peoplePicker)
        }
    }

    static func driveAddressCard(_ log: Log) -> [Written] {
        let address = PostalAddress(id: appText, label: appText, recipientName: appText, city: appText)
        _ = Stage(AddressCard(address, onSelect: {}, onEdit: {}, onDelete: {}).log(log))
        let events = AddressCardEvents(log: log)
        AddressCardLook.run(.select, id: address.id, events: events) {}
        AddressCardLook.run(.edit, id: address.id, events: events) {}
        AddressCardLook.run(.delete, id: address.id, events: events) {}
        // An action the card doesn't offer writes nothing.
        AddressCardLook.run(.delete, id: address.id, events: events, handler: nil)
        return [
            Written(.info, "selected id=<redacted>"),
            Written(.info, "editTapped"),
            Written(.info, "deleteTapped")
        ]
    }
}

extension LogCoverageTests.SilentComponent {
    /// Why a people component writes nothing; empty for any other, which the reasons test catches.
    var peopleReason: String {
        switch self {
        case .avatarPresence:
            "presence(_:) only draws whether the person is online, which the app gives; the app writes what changes it."
        case .avatarRing:
            "ring(_:) only draws the updates seen or the share it's given; the view that opens them writes it."
        case .avatarStack:
            "AvatarStack only draws the faces and count it's given; nothing in it can be tapped or changes by itself."
        default:
            ""
        }
    }
}
