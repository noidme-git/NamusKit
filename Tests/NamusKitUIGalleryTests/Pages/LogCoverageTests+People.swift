import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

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
        case .addressCard, .addressCardMenu:
            .writes(.addressCard)
        case .addressCardSelectable, .addressCardUnavailable:
            // An address card in a row only draws; the group around it writes the choice.
            .writes(.choiceGroup)
        case .avatarStack, .avatarStackOverflow:
            .silent(.avatarStack)
        case .peoplePicker:
            .writes(.peoplePicker)
        case .providerCard:
            .writes(.providerCard)
        }
    }

    static func driveAddressCard(_ log: Log) -> [Written] {
        let address = PostalAddress(id: appText, label: appText, recipientName: appText, city: appText)
        let items = [MenuAction(id: appText, appText) {}, MenuAction(id: "second", appText) {}]
        _ = Stage(AddressCard(address, onEdit: {}, onDelete: {}, menuItems: items).log(log))
        let events = AddressCardEvents(log: log)
        AddressCardLook.run(.edit, events: events) {}
        AddressCardLook.run(.delete, events: events) {}
        AddressCardLook.run(.menuItem("second"), events: events, menuItems: items)
        // An action the card doesn't offer writes nothing.
        AddressCardLook.run(.delete, events: events, handler: nil)
        AddressCardLook.run(.menuItem("gone"), events: events, menuItems: items)
        return [
            Written(.info, "editTapped"),
            Written(.info, "deleteTapped"),
            Written(.info, "menuItemChosen index=1")
        ]
    }

    /// Draws a ``ProviderCard`` whose name, facts and actions are the app's text, then chooses its second action as
    /// VoiceOver would, and returns what it writes.
    static func driveProviderCard(_ log: Log) -> [Written] {
        let words = Text(verbatim: appText)
        let actions = [MenuAction(id: appText, words) {}, MenuAction(id: "second", words) {}]
        _ = Stage(ProviderCard(
            appText,
            facts: [Fact(id: appText, label: words, value: .shown(words))],
            actions: actions
        ).log(log))
        let events = ProviderCardEvents(log: log)
        ProviderCardLook.run(.app("second"), actions: actions, events: events)
        // An action the card no longer holds writes nothing.
        ProviderCardLook.run(.app("gone"), actions: actions, events: events)
        // A badge explained writes under the badge's own category, so none of the card's entries.
        ProviderCardLook.explain(VerificationKind.phone.id, among: [.seller, .phone], log: log) { _ in }
        return [Written(.info, "actionTapped index=1")]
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
