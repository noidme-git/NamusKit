import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the people samples.
    static func peopleReading(of sample: PeopleSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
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
        case .avatarPhoto:
            .element(DecoratedAvatarLook.accessibility(presence: .online, ring: nil))
        case .addressCard:
            address(.notChosen, offers: [.edit, .delete])
        case .addressCardSelectable:
            address(.available(isSelected: true), offers: [.edit, .delete])
        case .addressCardUnavailable:
            .control(
                name: AddressCardLook.accessibility(
                    PeopleSampleView.work,
                    parts: AddressCardLook.parts(of: PeopleSampleView.work),
                    note: PeopleSampleView.unavailable,
                    choice: .unavailable(isSelected: false),
                    offers: []
                ),
                target: ButtonChromeLook.labelAccessibility
            )
        case .avatarStack:
            .element(AvatarStackLook.accessibility(names: ["Ada Lovelace", "Grace Hopper"], overflow: 0, label: nil))
        case .avatarStackOverflow:
            .element(AvatarStackLook.accessibility(
                names: Array(PeopleSampleView.crowd.prefix(3)),
                overflow: 117,
                label: nil
            ))
        case .peoplePicker:
            .element(SearchableChoiceListLook.accessibility(title: Text(verbatim: "Add members")))
        }
    }

    /// The gallery's home address card, chosen as `choice` says, offering `offers`: one element, and the card's
    /// button, its menu or both, each taking the keyboard's focus ring and taps over the minimum area.
    private static func address(_ choice: AddressCardLook.Choice, offers: Set<AddressCardLook.Action>) -> Reading {
        .control(
            name: AddressCardLook.accessibility(
                PeopleSampleView.home,
                parts: AddressCardLook.parts(of: PeopleSampleView.home),
                note: nil,
                choice: choice,
                offers: offers
            ),
            target: ButtonChromeLook.labelAccessibility
        )
    }
}
