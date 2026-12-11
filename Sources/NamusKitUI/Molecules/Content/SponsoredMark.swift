import NamusKitCore
import SwiftUI

/// Marks a paid placement as "Sponsored", with a button that explains why the person sees it: what a product card, a
/// banner or a carousel shows whenever someone paid for its place.
///
/// ```swift
/// SponsoredMark { showWhyThisAd(for: product.id) }
/// SponsoredMark()
/// ```
///
/// The words are the kit's own, so every paid placement says it the same way in every language; they're a caption
/// label in the caption's quieter colour, or a tone from the ``SponsoredMarkTokens``. Given `onExplain`, an
/// information button follows the words: the kit's small borderless ``IconButton``, which takes taps over at least
/// ``HitArea/minimumSize`` and shows the theme's focus ring under a keyboard.
///
/// VoiceOver reads "Sponsored", then the button, "Why am I seeing this ad?", which Voice Control also answers to as
/// "Why this ad".
///
/// It writes to the log under "ui.sponsored-mark", at info, each tap on its button; never what the placement is.
///
/// Don't hide it, shrink it below the caption or show it only on some paid placements: a placement someone paid for
/// always says so. Don't use it for the app's own promotions: those aren't paid placements.
///
/// - Made of: a label in ``CaptionLabelStyle`` with an ``Icon``, and an ``IconButton``.
/// - Used by: an app's product cards, banners and carousels that show paid placements.
public struct SponsoredMark: View {
    private let onExplain: (() -> Void)?

    /// Creates the mark.
    ///
    /// - Parameter onExplain: What the information button does, such as showing why the person sees the placement;
    ///   none, the default, for no button.
    public init(onExplain: (() -> Void)? = nil) {
        self.onExplain = onExplain
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The mark.
    public var body: some View {
        let tokens = theme.components.sponsoredMark
        HStack(spacing: tokens.spacing(in: theme)) {
            Label {
                Text(SponsoredMarkLook.sponsored)
            } icon: {
                Icon(systemImage: SponsoredMarkLook.symbol)
            }
            .labelStyle(CaptionLabelStyle(tone: tokens.tone))
            if let onExplain {
                IconButton(
                    title: Text(SponsoredMarkLook.explain),
                    otherNames: [Text(SponsoredMarkLook.explainShort)],
                    systemImage: SponsoredMarkLook.explainSymbol,
                    style: .borderless(tokens.tone ?? .accent),
                    role: nil
                ) {
                    SponsoredMarkLook.explain(onExplain, events: SponsoredMarkEvents(log: log))
                }
                .controlSize(.small)
            }
        }
        .textMarkRoom()
    }
}

/// A sponsored mark's words and symbols, and what its button does.
enum SponsoredMarkLook {
    /// The symbol before the words.
    static let symbol = "megaphone"
    /// The information button's symbol.
    static let explainSymbol = "info.circle"

    /// "Sponsored": the mark's words.
    static var sponsored: LocalizedStringResource {
        LocalizedStringResource(
            "Sponsored",
            bundle: #bundle,
            comment: "A small label on a product, banner or post someone paid to show here, as an advert."
        )
    }

    /// "Why am I seeing this ad?": the information button's name.
    static var explain: LocalizedStringResource {
        LocalizedStringResource(
            "Why am I seeing this ad?",
            bundle: #bundle,
            comment: """
                The spoken name of the information button beside a \
                Sponsored label; it explains why the advert shows.
                """
        )
    }

    /// "Why this ad": another name Voice Control answers to for the button.
    static var explainShort: LocalizedStringResource {
        LocalizedStringResource(
            "Why this ad",
            bundle: #bundle,
            comment: "A shorter name Voice Control answers to for the information button beside a Sponsored label."
        )
    }

    /// What a tap on the information button does: writes it to `events`, then runs `onExplain`.
    static func explain(_ onExplain: () -> Void, events: SponsoredMarkEvents) {
        events.explainTapped()
        onExplain()
    }
}

/// What a sponsored mark writes to the log, under "ui.sponsored-mark": a tap on its information button.
struct SponsoredMarkEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.sponsored-mark"

    /// Events written to `log`, under the sponsored mark's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the information button.
    func explainTapped() {
        log.info("explainTapped")
    }
}

#Preview("Sponsored mark") {
    ThemesPreview {
        VStack(alignment: .leading) {
            SponsoredMark {}
            SponsoredMark()
        }
    }
}
