import SwiftUI

/// A label as a small icon and a few words on one line, in caption type: "Forwarded", "Edited", "Sponsored",
/// "End-to-end encrypted", "Verified purchase".
///
/// The icon and the words take the caption's quieter text colour, which reads on every surface of the theme, bubbles
/// included, or a tone's text colour, which reads on the neutral surfaces and the tone's own; both grow with Dynamic
/// Type, and long words wrap under the first line rather than being cut. On the outgoing bubble, which is in the
/// accent, use the quieter colour or the accent.
///
/// ```swift
/// Label("Forwarded", systemImage: "arrowshape.turn.up.forward")
///     .labelStyle(.caption)
/// Label("Verified purchase", systemImage: "checkmark.seal")
///     .labelStyle(.caption(tone: .success))
/// ```
///
/// A label with no icon draws its words alone, from the leading edge. VoiceOver reads the words and skips the icon,
/// which says the same thing. Don't use it for something people tap;
/// put the label in a button, which gives it a tap area and a press response. It only draws, and writes nothing to
/// the log.
///
/// - Made of: the label's own icon and words, in the caption text role or a tone's text colour.
/// - Used by: ``Bubble``'s forwarded mark, ``CallHeader``'s note, ``CartRow``'s highlights, offers note, price
///   change and issue, ``CheckedField``'s answers, ``CouponField``'s outcome, ``DeliveryCheck``'s errors,
///   ``FormField``'s error,
///   ``LabelledInput``'s error,
///   ``LocationCard``'s live location,
///   ``AddressForm``'s errors,
///   ``ReviewComposer``'s errors,
///   ``BidPanel``'s errors,
///   ``PollCard``'s instruction, ``ProductCard``'s highlights and "In cart",
///   ``ProfileCard``'s and ``ProfileTile``'s highlights, ``SponsoredMark``, ``VariantPicker``'s "Choose one",
///   ``PersonTitle``'s and ``ThreadRow``'s status after the name,
///   ``GeneratedAnswerCard``'s disclosure,
///   ``RequestRow``'s warning,
///   ``PromotionTile``'s "Applied",
///   ``ListingRow``'s highlight,
///   ``VerificationList``'s statuses, and an app's message, review and post captions.
public struct CaptionLabelStyle: LabelStyle {
    /// The tone the label is drawn in; nil for the caption's quieter text colour.
    let tone: Tone?

    /// Creates the style.
    ///
    /// - Parameter tone: The tone the label is drawn in; nil, the default, for the caption's quieter text colour.
    public init(tone: Tone? = nil) {
        self.tone = tone
    }

    /// The label: its icon, then its words, in caption type.
    public func makeBody(configuration: Configuration) -> some View {
        CaptionLabel(configuration: configuration, look: Self.look(tone: tone))
    }

    /// How the label's words and icon look: the caption role, or caption type in `tone`'s text colour.
    static func look(tone: Tone?) -> TextLook {
        var look = TextRole.caption.look
        if let tone {
            look.coloring = .tone(tone)
        }
        return look
    }

    /// What VoiceOver hears of the label: one element, its words.
    static let accessibility = ViewAccessibility(element: .combined)

    /// What VoiceOver reads for the icon: nothing, since the words say what it means.
    static let iconAccessibility = ViewAccessibility.hidden
}

extension LabelStyle where Self == CaptionLabelStyle {
    /// A small icon and a few words on one line, in the caption's quieter text colour.
    public static var caption: CaptionLabelStyle {
        CaptionLabelStyle()
    }

    /// A small icon and a few words on one line, in `tone`'s text colour.
    public static func caption(tone: Tone) -> CaptionLabelStyle {
        CaptionLabelStyle(tone: tone)
    }
}

/// A caption label's icon and words, beside each other on their first line.
private struct CaptionLabel: View {
    let configuration: LabelStyleConfiguration
    let look: TextLook

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            configuration.icon
                .viewAccessibility(CaptionLabelStyle.iconAccessibility)
            configuration.title
        }
        .textLook(look)
        .viewAccessibility(CaptionLabelStyle.accessibility)
    }
}

#Preview("Caption label") {
    ThemesPreview {
        VStack(alignment: .leading) {
            Label(String("Forwarded"), systemImage: "arrowshape.turn.up.forward")
                .labelStyle(.caption)
            Label(String("Verified purchase"), systemImage: "checkmark.seal")
                .labelStyle(.caption(tone: .success))
            Label(String("Sponsored"), systemImage: "megaphone")
                .labelStyle(.caption(tone: .warning))
        }
    }
}
