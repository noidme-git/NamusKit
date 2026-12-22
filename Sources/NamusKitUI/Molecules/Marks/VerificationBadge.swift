import NamusKitCore
import SwiftUI

/// A mark that something was verified: a person's identity, photos, phone or email, a reviewer's purchase, a seller,
/// or something the app checks itself.
///
/// It shows the kind's symbol in the accent's colour, and with `showsCaption` the kind's words beside it, such as
/// "Photo verified": the kit's own words for its kinds, in its String Catalog, and the app's for a custom kind. The
/// words wrap rather than being cut off, and at accessibility text sizes they sit below the symbol. VoiceOver reads
/// them whether or not they show. The words keep room around them for the marks Devanagari, Tamil and Telugu draw past
/// a line's box, and the two symbols that draw past their own box at one side, the phone's and the identity's, keep
/// the same room there wherever that side meets the badge's edge, under any kind, so what the badge draws stays inside
/// it. Given `onExplain`, the badge is a button that opens the app's explanation of what was checked, takes taps over
/// at least ``HitArea/minimumSize``, and tells VoiceOver that it shows what was checked.
///
/// ```swift
/// VerificationBadge(.photo)
/// VerificationBadge(.purchase, showsCaption: true)
/// VerificationBadge(.identity, showsCaption: true) { showsVerificationInfo = true }
/// ```
///
/// Whether a badge explains is part of what it is: keep `onExplain` given, or nil, for as long as the badge is shown.
/// A badge given a handler only some of the time changes from a button to a mark and back, and loses its state each
/// time; for one that can't explain for a while, keep the handler and decide inside it, or give each kind of badge its
/// own place in the layout.
///
/// The app decides what is verified; the badge only shows it. Each tap to explain is written to the log at info,
/// under "ui.verification-badge", with the kind: the kit's name for its own kinds, and only "custom" and the redacted
/// identifier for the app's.
///
/// Don't use it for a state that isn't the result of a check, such as "Popular": that's a ``Badge``.
///
/// - Made of: an ``Icon`` of the kind's symbol in the accent, its words in the footnote style, ``TextMarkRoom`` around
///   the words and at the side a symbol draws past, and a `Button` when it explains.
/// - Used by: ``PersonTitle``, ``ProfileCard``, ``ProfileTile``, ``RequestRow`` and ``ThreadRow``, after the person's
///   name, ``QuestionAnswerRow`` and ``ReviewRow``, for a verified purchase, ``SecurityCodeCard``, once its code is
///   verified, ``ProviderCard``, under the provider's name, and an app's profiles and sellers.
public struct VerificationBadge: View {
    private let kind: VerificationKind
    private let showsCaption: Bool
    private let onExplain: (() -> Void)?

    /// Creates a badge.
    ///
    /// - Parameters:
    ///   - kind: What was verified.
    ///   - showsCaption: Whether the kind's words show beside the symbol. VoiceOver reads them either way.
    ///   - onExplain: What a tap does, such as showing what was checked and how; nil for a badge that only shows.
    public init(_ kind: VerificationKind, showsCaption: Bool = false, onExplain: (() -> Void)? = nil) {
        self.kind = kind
        self.showsCaption = showsCaption
        self.onExplain = onExplain
    }

    @EnvironmentLog private var log

    /// The badge, as a button when it explains.
    public var body: some View {
        if onExplain != nil {
            Button {
                explain(log: log)
            } label: {
                VerificationBadgeMark(kind: kind, showsCaption: showsCaption)
            }
            .buttonStyle(MarkButtonStyle())
            .viewAccessibility(Self.explainAccessibility)
        } else {
            VerificationBadgeMark(kind: kind, showsCaption: showsCaption)
        }
    }

    /// What VoiceOver hears of a badge that explains: a button, by the kind's words, which it says shows what was
    /// checked. Voice Control answers to the same words, which the badge shows when it has a caption.
    static var explainAccessibility: ViewAccessibility {
        ViewAccessibility(hint: explainHint)
    }

    /// What VoiceOver says a badge that explains does when it's activated.
    static var explainHint: ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "Shows what was checked",
            bundle: #bundle,
            comment: "VoiceOver's hint on a verification badge people can tap: it explains what was verified, and how."
        ))
    }

    /// The one look of a badge's symbol and words: the tag role's weight at the footnote size, in the quieter text
    /// colour, which the symbol takes in all but its colour, the accent's.
    static let look = TextLook(.tag, textStyle: .footnote, coloring: .secondary)

    /// What a tap does: explains the badge's kind, as ``explain(_:log:onExplain:)`` does.
    func explain(log: Log) {
        Self.explain(kind, log: log) { onExplain?() }
    }

    /// Explains `kind`, from a badge's tap or a card's VoiceOver action alike: writes it to `log` under the badge's
    /// category, then runs the app's explanation, `onExplain`.
    static func explain(_ kind: VerificationKind, log: Log, onExplain: () -> Void) {
        VerificationBadgeEvents(log: log).explainTapped(kind)
        onExplain()
    }
}

/// What a verification badge writes to the log, under "ui.verification-badge": a tap to explain, or a card's VoiceOver
/// action, through ``VerificationBadge/explain(_:log:onExplain:)``.
struct VerificationBadgeEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.verification-badge"

    /// Events written to `log`, under the badge's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the badge to learn what was checked: the kit's name of its own kinds, and only the redacted
    /// identifier of the app's, which the app chose.
    func explainTapped(_ kind: VerificationKind) {
        if case .custom(let id, _, _) = kind {
            log.info("explainTapped kind=custom id=\(redacted: id)")
        } else {
            log.info("explainTapped kind=\(public: kind.id)")
        }
    }
}

extension VerificationKind {
    /// The SF Symbol a badge shows: one for each of the kit's kinds, so a row of badges tells them apart without
    /// their words (a purchase is a sealed receipt, a seller a seal), and the app's own for a custom kind.
    var badgeSymbol: String {
        switch self {
        case .identity: "person.badge.shield.checkmark.fill"
        case .photo: "photo.badge.checkmark.fill"
        case .phone: "phone.fill.badge.checkmark"
        case .email: "envelope.badge.shield.half.filled"
        case .purchase: "checkmark.seal.text.page.fill"
        case .seller: "checkmark.seal.fill"
        case .custom(_, _, let systemImage): systemImage
        }
    }

    /// The sides of a badge's symbol it draws past, in `direction`, where the badge keeps room so it stays inside:
    /// the phone's handset reaches past the symbol's left side and the identity's shield past its right, by about a
    /// point and a half at the default text size, whichever kind shows them, the kit's or the app's. A symbol isn't
    /// mirrored for right-to-left reading, so it passes the same side in both directions, the leading side in one and
    /// the trailing in the other. None for every other symbol, which stays inside and is drawn just as the bare symbol
    /// draws.
    func badgeSymbolOverhang(in direction: LayoutDirection) -> Edge.Set {
        switch badgeSymbol {
        case "phone.fill.badge.checkmark": direction == .leftToRight ? .leading : .trailing
        case "person.badge.shield.checkmark.fill": direction == .leftToRight ? .trailing : .leading
        default: []
        }
    }

    /// What VoiceOver hears of a badge's mark, its symbol and words: one element, read by the kind's words, whether or
    /// not they show.
    var badgeAccessibility: ViewAccessibility {
        .reading(.given(badgeTitle))
    }

    /// The words a badge shows and VoiceOver reads: the kit's own for its kinds, and the app's for a custom kind.
    var badgeTitle: Text {
        switch self {
        case .identity:
            Text(
                "Identity verified",
                bundle: #bundle,
                comment: "A verification badge's words: the person's identity was checked against an official ID."
            )
        case .photo:
            Text(
                "Photo verified",
                bundle: #bundle,
                comment: "A verification badge's words: the person's photos were checked to be of them."
            )
        case .phone:
            Text(
                "Phone verified",
                bundle: #bundle,
                comment: "A verification badge's words: the person's phone number was checked."
            )
        case .email:
            Text(
                "Email verified",
                bundle: #bundle,
                comment: "A verification badge's words: the person's email address was checked."
            )
        case .purchase:
            Text(
                "Verified purchase",
                bundle: #bundle,
                comment: "A verification badge's words on a review: the reviewer bought what they reviewed."
            )
        case .seller:
            Text(
                "Verified seller",
                bundle: #bundle,
                comment: "A verification badge's words: the marketplace checked the seller."
            )
        case .custom(_, let title, _):
            title
        }
    }
}

/// The badge's symbol and, if shown, its words, which wrap, beside it or, at accessibility text sizes, below it: one
/// element, which VoiceOver reads by the words.
private struct VerificationBadgeMark: View {
    let kind: VerificationKind
    let showsCaption: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        let layout = theme.sideBySideLayout(spacing: theme.spacing.xSmall, stackedSpacing: theme.spacing.xxSmall)
        let wordsFollow = showsCaption && !theme.stacksContent
        layout {
            // The symbol is drawn in the words' type, and where it reaches past its box, as a script's marks do, the
            // words' room keeps it inside, at that side alone, where it meets the badge's edge. In a row, the words
            // follow the symbol, and its ink there only reaches into the space before them; in a column, the symbol is
            // the badge's edge on both sides wherever it's wider than its words.
            Icon(systemImage: kind.badgeSymbol, coloring: .accent)
                .textMarkRoom(kind.badgeSymbolOverhang(in: layoutDirection).subtracting(wordsFollow ? .trailing : []))
            if showsCaption {
                kind.badgeTitle
                    .fixedSize(horizontal: false, vertical: true)
                    .textMarkRoom()
            }
        }
        // One look for the seal and its words: the symbol takes the words' size and weight, in its own colour.
        .textLook(VerificationBadge.look)
        .viewAccessibility(kind.badgeAccessibility)
    }
}

#Preview("Verification badge") {
    ThemesPreview {
        VerificationBadge(.photo)
        VerificationBadge(.identity, showsCaption: true)
        VerificationBadge(.purchase, showsCaption: true) {}
        VerificationBadge(
            .custom(id: "background", title: Text(verbatim: "Background checked"), systemImage: "shield"),
            showsCaption: true
        )
    }
}
