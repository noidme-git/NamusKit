import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the people molecules' samples.
    static func peopleReading(of sample: PeopleSample) -> Reading {
        switch sample {
        case .avatarPresence:
            .element(DecoratedAvatarLook.accessibility(presence: .online, ring: nil))
        case .avatarPresenceLarge:
            .element(DecoratedAvatarLook.accessibility(presence: .composing(.text), ring: nil))
        case .avatarEditable:
            .control(
                name: AvatarEditableLook.button(tokens: AvatarEditableTokens()) {}.accessibility,
                target: ButtonChromeLook.labelAccessibility
            )
        case .avatarRingSegments:
            .element(DecoratedAvatarLook.accessibility(presence: nil, ring: .segments(seen: [true, false, false])))
        case .avatarRingProgress:
            .element(DecoratedAvatarLook.accessibility(presence: nil, ring: .progress(0.4, tone: .warning)))
        case .avatarDecorated:
            .element(DecoratedAvatarLook.accessibility(presence: .online, ring: .segments(seen: [true, false])))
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
