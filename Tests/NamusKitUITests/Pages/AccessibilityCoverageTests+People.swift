import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the people molecules' samples.
    static func peopleReading(of sample: PeopleSample) -> Reading {
        switch sample {
        case .avatarPresence:
            .element(AvatarPresenceLook.accessibility(.online))
        case .avatarPresenceLarge:
            .element(AvatarPresenceLook.accessibility(.composing(.text)))
        case .avatarEditable:
            .control(
                name: IconButton(
                    title: AvatarEditableLook.editName,
                    otherNames: [AvatarEditableLook.otherEditName],
                    systemImage: AvatarEditableLook.systemImage,
                    style: .primary,
                    role: nil
                ) {}
                .accessibility,
                target: ButtonChromeLook.labelAccessibility
            )
        case .avatarRingSegments:
            .element(AvatarRingLook.accessibility(.segments(seen: [true, false, false])))
        case .avatarRingProgress:
            .element(AvatarRingLook.accessibility(.progress(0.4, tone: .warning)))
        case .addressCard:
            address(isSelected: false, offers: [.edit, .delete])
        case .addressCardSelectable:
            address(isSelected: true, offers: [.select, .edit, .delete])
        case .addressCardUnavailable:
            .element(AddressCardLook.accessibility(
                PeopleSampleView.work,
                parts: AddressCardLook.parts(of: PeopleSampleView.work),
                note: PeopleSampleView.unavailable,
                isSelected: false,
                offers: []
            ))
        }
    }

    /// The gallery's home address card, `isSelected` or not, offering `offers`.
    private static func address(isSelected: Bool, offers: Set<AddressCardLook.Action>) -> Reading {
        .element(AddressCardLook.accessibility(
            PeopleSampleView.home,
            parts: AddressCardLook.parts(of: PeopleSampleView.home),
            note: nil,
            isSelected: isSelected,
            offers: offers
        ))
    }
}
