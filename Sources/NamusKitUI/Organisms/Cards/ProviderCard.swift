import NamusKitCore
import SwiftUI

/// Whoever provides a thing, on one card: a seller in a marketplace, a host, a tutor, a clinic or any service. Their
/// face, their name and what was checked about them, what people rated them, a few facts, and the app's own actions,
/// such as contacting them or seeing who else sells the same thing.
///
/// ```swift
/// ProviderCard(
///     seller.name,
///     photo: seller.photo,
///     verification: seller.isVerified ? .seller : nil,
///     rating: seller.rating,
///     facts: [Fact(id: "ships", label: Text("Ships from"), value: .shown(Text(verbatim: seller.city)))],
///     actions: [
///         MenuAction(id: "contact", "Contact", systemImage: "message") { contact(seller) },
///         MenuAction(id: "others", "Other sellers") { showOtherSellers() }
///     ]
/// )
/// ```
///
/// The face is an ``Avatar`` with the app's photo over the name's initials. Beside it, the name and, where the app says
/// what was checked, a ``VerificationBadge`` with its words; under them the rating, compact, where the app gives one,
/// which says "No ratings yet" before anyone has rated. Then each fact as a ``FactRow``, and the app's actions as
/// buttons, in its order and its words, which wrap onto more lines as they grow. The card offers no action of its own:
/// what people can do with a provider is the app's to say. It draws on the theme's card surface, inset by the theme's
/// spacing; at the accessibility text sizes the face sits over the words.
///
/// - States: verified or not; rated, not yet rated, or without a rating; with facts and actions, or without.
/// - Interactions: the app's actions, from their buttons or VoiceOver's actions.
///
/// VoiceOver reads the card as one element, the name, what was checked, the rating and the facts in the order they're
/// drawn, its face left out since the name says who it is; the app's actions are offered by their titles among its
/// actions, which Voice Control and Full Keyboard Access offer too, so the buttons themselves aren't read again.
/// Everything wraps at every text size and starts at the leading edge, so it mirrors in right-to-left languages.
///
/// It writes to the log under "ui.provider-card", at info, each of the app's actions a person chooses, by its place
/// among them, from its button or VoiceOver alike. Never the name, the facts, an action's words or its identifier. Its
/// face writes its own photo's loads, and its badge a tap to explain what was checked.
///
/// Don't use it for a person's profile: that's a ``ProfileCard``. Don't use it for a product: that's a
/// ``ProductCard``.
///
/// - Made of: a ``DecoratedAvatar`` with the app's photo, the name in a text role, a ``VerificationBadge``, a
///   ``RatingIndicator``, ``FactRow``s, and the app's ``MenuAction``s as buttons in the ``SecondaryButtonStyle``,
///   wrapped as a ``FlowStack`` wraps, on the card `surface(_:)`.
/// - Used by: an app's product pages, listings and bookings, for whoever sells, hosts or serves.
public struct ProviderCard: View {
    private let name: String
    private let photo: ImageReference?
    private let verification: VerificationKind?
    private let rating: RatingSummary?
    private let facts: [Fact]
    private let actions: [MenuAction]

    /// Creates a provider's card.
    ///
    /// - Parameters:
    ///   - name: The provider's name, shown as it is: the initials on the face until its photo loads, and what
    ///     VoiceOver reads first.
    ///   - photo: The provider's photo or logo, loaded through the app's ``ImageLoader``; none by default, which keeps
    ///     the initials.
    ///   - verification: What the app checked about the provider, such as ``VerificationKind/seller``; nil, the
    ///     default, for nothing checked.
    ///   - rating: What people rated the provider; nil, the default, shows no rating.
    ///   - facts: Facts about the provider, in order, such as where they ship from; none by default.
    ///   - actions: What people can do with the provider, in the app's words and order, such as contacting them; none
    ///     by default.
    public init(
        _ name: String,
        photo: ImageReference? = nil,
        verification: VerificationKind? = nil,
        rating: RatingSummary? = nil,
        facts: [Fact] = [],
        actions: [MenuAction] = []
    ) {
        self.name = name
        self.photo = photo
        self.verification = verification
        self.rating = rating
        self.facts = facts
        self.actions = actions
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let events = ProviderCardEvents(log: log)
        let actions = actions
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            header
            ForEach(facts) { fact in
                FactRow(fact)
            }
            if !actions.isEmpty {
                buttons(events: events)
            }
        }
        .padding(theme.spacing.medium)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
        .viewAccessibility(ProviderCardLook.accessibility(actions: actions)) { (action: ProviderCardLook.Action) in
            ProviderCardLook.run(action, actions: actions, events: events)
        }
    }

    /// The face beside the name, what was checked and the rating; over them at the accessibility text sizes.
    private var header: some View {
        let layout = theme.sideBySideLayout(
            alignment: .top,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.xSmall
        )
        return layout {
            Avatar(name, size: .medium)
                .photo(photo)
                .viewAccessibility(ProviderCardLook.faceAccessibility)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                Text(verbatim: name)
                    .textRole(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                if let verification {
                    VerificationBadge(verification, showsCaption: true)
                }
                if let rating {
                    RatingIndicator(rating, style: .compact)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom()
    }

    /// The app's actions as buttons, in its order, wrapping as they grow; left out of what VoiceOver reads, as the card
    /// offers each among its actions.
    private func buttons(events: ProviderCardEvents) -> some View {
        FlowStack(spacing: \.xSmall) {
            ForEach(actions) { item in
                MenuActionButton(item: item) {
                    ProviderCardLook.run(.app(item.id), actions: actions, events: events)
                }
            }
        }
        .buttonStyle(.secondary)
        .controlSize(.small)
        .viewAccessibility(ProviderCardLook.buttonsAccessibility)
    }
}

#Preview {
    ThemesPreview {
        ProviderCard(
            "Asha Textiles",
            verification: .seller,
            rating: RatingSummary(average: 4.6, count: 2_310),
            facts: [Fact(id: "ships", label: Text(verbatim: "Ships from"), value: .shown(Text(verbatim: "Pune")))],
            actions: [
                MenuAction(id: "contact", String("Contact"), systemImage: "message") {},
                MenuAction(id: "others", String("Other sellers")) {}
            ]
        )
        ProviderCard("Lakeside Homestay", rating: RatingSummary(average: 0, count: 0))
    }
    .frame(width: 360)
}
