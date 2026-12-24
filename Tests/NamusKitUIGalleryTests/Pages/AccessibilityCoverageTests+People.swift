import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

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
            address(PeopleSampleView.home, offers: [.edit, .delete])
        case .addressCardSelectable:
            // The row's button, named by the card it holds; the card offers nothing of its own there.
            address(PeopleSampleView.home, offers: [])
        case .addressCardUnavailable:
            address(PeopleSampleView.work, offers: [])
        case .addressCardMenu:
            addressMenu
        case .avatarStack:
            .element(AvatarStackLook.accessibility(names: ["Ada Lovelace", "Grace Hopper"], overflow: 0, label: nil))
        case .avatarStackOverflow:
            .element(AvatarStackLook.accessibility(
                names: Array(PeopleSampleView.crowd.prefix(3)),
                overflow: 117,
                label: nil
            ))
        case .peoplePicker:
            // Under its limit, the count beside the title says how many are chosen, so the list has no value.
            .element(SearchableChoiceListLook.accessibility(
                title: Text(verbatim: "Add members"),
                selection: .multiple(.constant([]), limit: 3)
            ))
        case .providerCard:
            provider
        }
    }

    /// The address card with its own menu: one element, read by the card, offering Edit, Delete and the app's items.
    private static var addressMenu: Reading {
        .control(
            name: AddressCardLook.accessibility(
                PeopleSampleView.homeWithInstructions,
                parts: AddressCardLook.parts(of: PeopleSampleView.homeWithInstructions),
                note: nil,
                offers: [.edit, .delete],
                menuItems: PeopleSampleView.addressMenu
            ),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// The provider's card: one element, its words read together, offering the app's actions by their titles, and the
    /// way to have its marks explained.
    private static var provider: Reading {
        .element(ProviderCardLook.accessibility(
            actions: PeopleSampleView.providerActions,
            explaining: PeopleSampleView.providerVerifications
        ))
    }

    /// One of the gallery's address cards, offering `offers`: one element, read by the card, and the menu that offers
    /// them, or the row it's chosen in, taking the keyboard's focus ring and taps over the minimum area.
    private static func address(_ address: PostalAddress, offers: Set<AddressCardLook.Action>) -> Reading {
        .control(
            name: AddressCardLook.accessibility(
                address,
                parts: AddressCardLook.parts(of: address),
                note: nil,
                offers: offers
            ),
            target: ButtonChromeLook.labelAccessibility
        )
    }
}
