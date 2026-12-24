import NamusKitUI
import SwiftUI

/// The samples of the components about a person and where they live: an avatar's photo, presence dot, edit button and
/// ring, alone and together, a saved address on a card, a stack of faces, a list to choose people from, and a
/// provider's card.
enum PeopleSample: String, CaseIterable {
    case avatarPresence
    case avatarPresenceLarge
    case avatarEditable
    case avatarRingSegments
    case avatarRingProgress
    case avatarDecorated
    case avatarPhoto
    case addressCard
    case addressCardSelectable
    case addressCardUnavailable
    case addressCardMenu
    case avatarStack
    case avatarStackOverflow
    case peoplePicker
    case providerCard
}

/// One of the people samples, drawn with the theme above it.
struct PeopleSampleView: View {
    let sample: PeopleSample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let name = "Ada Lovelace"
    private static let other = "Grace Hopper"
    /// Why the unavailable address can't be chosen, under its card.
    static var unavailable: Text { Text(verbatim: "Doesn't deliver here") }
    private static let width: CGFloat = 320
    /// The people the stack with more than it shows is drawn from.
    static let crowd = ["Ada Lovelace", "Grace Hopper", "Alan Turing", "Katherine Johnson", "Edsger Dijkstra"]
    /// The people the picker offers: the crowd, the last of them already in the group.
    static let members = crowd.map { name in
        PeoplePicker.Person(
            id: name,
            name: name,
            disabledReason: name == crowd.last ? Text(verbatim: "Already in the group") : nil
        )
    }

    /// The address the card samples show, the default one.
    static let home = PostalAddress(
        id: "home",
        label: "Home",
        recipientName: name,
        phoneNumber: SamplePhoneNumber.full,
        lines: ["Flat 4B", "2nd Cross Road"],
        landmark: "Near the post office",
        city: "Bengaluru",
        region: "Karnataka",
        postalCode: "560001",
        countryCode: "IN",
        isDefault: true
    )

    /// The address the menu card sample shows, with the person's instructions for whoever delivers there.
    static let homeWithInstructions = PostalAddress(
        id: "home",
        label: "Home",
        recipientName: name,
        lines: ["Flat 4B", "2nd Cross Road"],
        city: "Bengaluru",
        postalCode: "560001",
        countryCode: "IN",
        instructions: "Leave it with the guard at the gate",
        isDefault: true
    )

    /// The app's own items the menu card sample offers after Edit and Delete.
    static let addressMenu = [
        MenuAction(id: "default", Text(verbatim: "Set as default"), systemImage: "star") {},
        MenuAction(id: "share", Text(verbatim: "Share"), systemImage: "square.and.arrow.up") {}
    ]

    /// What the provider's card sample says of them, and what it offers.
    static let providerFacts = [
        Fact(id: "experience", label: Text(verbatim: "Experience"), value: .shown(Text(verbatim: "8 years"))),
        Fact(id: "languages", label: Text(verbatim: "Speaks"), value: .shown(Text(verbatim: "English, Hindi")))
    ]
    /// What was checked about the provider of the card sample, each of which its badge explains: the seller, then
    /// their number.
    static let providerVerifications: [VerificationKind] = [.seller, .phone]
    /// The app's actions on the provider's card sample, in its order.
    static let providerActions = [
        MenuAction(id: "contact", Text(verbatim: "Contact"), systemImage: "message") {},
        MenuAction(id: "book", Text(verbatim: "Book"), systemImage: "calendar") {}
    ]

    /// The address the unavailable card sample shows.
    static let work = PostalAddress(
        id: "work",
        label: "Work",
        recipientName: other,
        lines: ["12 Park Street"],
        city: "Kolkata",
        region: "West Bengal",
        postalCode: "700016",
        countryCode: "IN"
    )

    var body: some View {
        switch sample {
        case .avatarPresence:
            Avatar(Self.name).presence(.online)
        case .avatarPresenceLarge:
            Avatar(Self.other, size: .large).presence(.composing(.text))
        case .avatarEditable:
            Avatar(Self.name, size: .extraLarge).editable {}
        case .avatarRingSegments:
            Avatar(Self.name).ring(AvatarRing.segments(seen: [true, false, false]))
        case .avatarRingProgress:
            Avatar(Self.other, size: .large).ring(AvatarRing.progress(0.4, tone: .warning))
        case .avatarDecorated:
            Avatar(Self.other, size: .large).ring(AvatarRing.segments(seen: [true, false])).presence(.online)
        case .avatarPhoto:
            Avatar(Self.name, size: .large).photo(ImageReference(id: "person-photo")).presence(.online)
        case .addressCard:
            AddressCard(Self.home, onEdit: {}, onDelete: {})
                .frame(width: Self.width)
        case .addressCardSelectable:
            ChoiceGroup(Text(verbatim: "Deliver to"), options: [Self.home, Self.work], selection: .constant("home")) {
                AddressCard($0)
            }
            .rowAccessory { _ in
                IconButton(Text(verbatim: "Edit"), systemImage: "pencil") {}
            }
            .frame(width: Self.width)
        case .addressCardUnavailable:
            ChoiceGroup(Text(verbatim: "Deliver to"), options: [Self.work], selection: .constant(nil)) {
                AddressCard($0)
            } disabledReason: { _ in
                Self.unavailable
            }
            .frame(width: Self.width)
        case .addressCardMenu:
            AddressCard(Self.homeWithInstructions, onEdit: {}, onDelete: {}, menuItems: Self.addressMenu)
                .frame(width: Self.width)
        case .avatarStack:
            AvatarStack([Avatar(Self.name, size: .small), Avatar(Self.other, size: .small)])
        case .avatarStackOverflow:
            AvatarStack(Self.crowd.map { Avatar($0, size: .small) }, total: 120)
        case .peoplePicker:
            PeoplePicker(
                Text(verbatim: "Add members"),
                people: Self.members,
                selection: .constant([Self.name, Self.crowd[2]]),
                limit: 3
            )
            .frame(width: Self.width, height: 480)
        case .providerCard:
            ProviderCard(
                Self.name,
                photo: ImageReference(id: "person-photo"),
                verifications: Self.providerVerifications,
                onExplainVerification: { _ in },
                rating: RatingSummary(average: 4.8, count: 212),
                facts: Self.providerFacts,
                actions: Self.providerActions
            )
            .frame(width: Self.width)
        }
    }
}
