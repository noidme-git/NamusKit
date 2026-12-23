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
///     verifications: seller.checks,
///     onExplainVerification: { kind in explaining = kind },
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
/// what was checked, a ``VerificationBadge`` with its words for each kind, once each in the app's order, wrapping onto
/// more lines as they grow; under them the rating, compact, where the app gives one, which says "No ratings yet" before
/// anyone has rated. Then each fact as a ``FactRow``, and the app's actions as
/// buttons, in its order and its words, which wrap onto more lines as they grow. The card offers no action of its own:
/// what people can do with a provider is the app's to say. It draws on the theme's card surface, inset by the theme's
/// spacing; at the accessibility text sizes the face sits over the words.
///
/// Given `onExplainVerification`, each badge explains its kind on a tap, and the card offers the same among its
/// actions, by the kind's words, before the app's own. Keep the handler given, or nil, for as long as the card shows,
/// as ``VerificationBadge`` asks: a badge that explains only some of the time changes from a button to a mark and back.
///
/// - States: verified once, several times, or not; rated, not yet rated, or without a rating; with facts and actions,
///   or without.
/// - Interactions: explaining what was checked, from its badge or VoiceOver's action; the app's actions, from their
///   buttons or VoiceOver's actions.
///
/// VoiceOver reads the card as one element, the name, what was checked as one list of the kinds' words, the rating and
/// the facts in the order they're drawn, its face left out since the name says who it is. What was checked, and the
/// app's actions, are offered by their words among its actions, which Voice Control and Full Keyboard Access offer too,
/// so the badges' buttons and the action buttons aren't read again.
/// Everything wraps at every text size and starts at the leading edge, so it mirrors in right-to-left languages.
///
/// It writes to the log under "ui.provider-card", at info, each of the app's actions a person chooses, by its place
/// among them, from its button or VoiceOver alike. Never the name, the facts, an action's words or its identifier. Each
/// explanation is written as the badge writes it, under "ui.verification-badge", from a tap or VoiceOver alike. Its
/// face writes its own photo's loads.
///
/// Don't use it for a person's profile: that's a ``ProfileCard``. Don't use it for a product: that's a
/// ``ProductCard``.
///
/// - Made of: a ``DecoratedAvatar`` with the app's photo, the name in a text role, ``VerificationBadge``s wrapped as a
///   ``FlowStack`` wraps, a ``RatingIndicator``, ``FactRow``s, and the app's ``MenuAction``s as buttons in the
///   ``SecondaryButtonStyle``, wrapped as a ``FlowStack`` wraps, on the card `surface(_:)`.
/// - Used by: an app's product pages, listings and bookings, for whoever sells, hosts or serves.
public struct ProviderCard: View {
    private let name: String
    private let photo: ImageReference?
    private let verifications: [VerificationKind]
    private let onExplainVerification: ((VerificationKind) -> Void)?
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
    ///   - verifications: What the app checked about the provider, in its order, such as ``VerificationKind/seller``
    ///     and ``VerificationKind/phone``; a kind given twice shows once. None, the default, for nothing checked.
    ///   - onExplainVerification: What explaining a kind does, such as showing what was checked and how, from its
    ///     badge or VoiceOver's action; nil, the default, for badges that only show.
    ///   - rating: What people rated the provider; nil, the default, shows no rating.
    ///   - facts: Facts about the provider, in order, such as where they ship from; none by default.
    ///   - actions: What people can do with the provider, in the app's words and order, such as contacting them; none
    ///     by default.
    public init(
        _ name: String,
        photo: ImageReference? = nil,
        verifications: [VerificationKind] = [],
        onExplainVerification: ((VerificationKind) -> Void)? = nil,
        rating: RatingSummary? = nil,
        facts: [Fact] = [],
        actions: [MenuAction] = []
    ) {
        self.name = name
        self.photo = photo
        self.verifications = verifications
        self.onExplainVerification = onExplainVerification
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
        let shown = NameMarksLook.shown(verifications)
        let explaining = onExplainVerification == nil ? [] : shown
        let onExplain = onExplainVerification
        let log = log
        let accessibility = ProviderCardLook.accessibility(actions: actions, explaining: explaining)
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            header(shown)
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
        .viewAccessibility(accessibility) { (action: ProviderCardLook.Action) in
            switch action {
            case .explain(let id):
                ProviderCardLook.explain(id, among: explaining, log: log) { onExplain?($0) }
            case .app:
                ProviderCardLook.run(action, actions: actions, events: events)
            }
        }
    }

    /// The face beside the name, what was checked and the rating; over them at the accessibility text sizes.
    private func header(_ shown: [VerificationKind]) -> some View {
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
                if !shown.isEmpty {
                    checks(shown)
                }
                if let rating {
                    RatingIndicator(rating, style: .compact)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom()
    }

    /// Each kind checked, with its words, wrapping as they grow; one plain list of the kinds' words to VoiceOver,
    /// inside the card, which offers each explanation among its actions. Each badge explains its kind on a tap where
    /// the app says how.
    private func checks(_ shown: [VerificationKind]) -> some View {
        FlowStack(spacing: \.xSmall) {
            ForEach(shown) { kind in
                if let onExplainVerification {
                    VerificationBadge(kind, showsCaption: true) { onExplainVerification(kind) }
                } else {
                    VerificationBadge(kind, showsCaption: true)
                }
            }
        }
        .viewAccessibility(NameMarksLook.accessibility(shown, highlight: nil))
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
            verifications: [.seller, .phone],
            onExplainVerification: { _ in },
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
