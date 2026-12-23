import SwiftUI

/// The marks after a person's name: what the app says was checked, each kind once as a ``VerificationBadge`` without
/// words, in the order given, then one ``Highlight``, such as "Top rated". The one place the kit draws marks after a
/// name.
///
/// At the standard text sizes the marks keep to the name's line, and where it's narrow they give way: the highlight's
/// words first, then its symbol, while the checks always stay. At the accessibility sizes they show whole, and the
/// highlight's words wrap. VoiceOver reads them as one part, the checks' words and then the highlight's, whichever
/// form shows, so nothing that gave way is lost. With nothing to show it draws nothing, so a name without marks has no
/// gap after it. Its badges never explain, so no button sits inside the button of a row. It only draws, and writes
/// nothing to the log.
///
/// - Made of: ``VerificationBadge``s and a ``HighlightLabel``.
/// - Used by: ``PersonTitle``, ``ProfileCard``, ``ProfileTile``, ``RequestRow`` and ``ThreadRow``.
struct NameMarks: View {
    private let shown: [VerificationKind]
    private let highlight: Highlight?
    private let spacing: CGFloat?

    /// The marks of `verifications`, each kind once, then `highlight`, `spacing` apart: the theme's smallest space
    /// where it's nil.
    init(_ verifications: [VerificationKind], highlight: Highlight? = nil, spacing: CGFloat? = nil) {
        shown = NameMarksLook.shown(verifications)
        self.highlight = highlight
        self.spacing = spacing
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if !shown.isEmpty || highlight != nil {
            Group {
                if theme.stacksContent {
                    marks(.whole, keepsOneLine: false)
                } else {
                    // The widest form that fits the line: what gave way is still read, by the reading below.
                    ViewThatFits(in: .horizontal) {
                        ForEach(NameMarksLook.forms(highlight: highlight), id: \.self) { form in
                            marks(form, keepsOneLine: true)
                        }
                    }
                }
            }
            .viewAccessibility(NameMarksLook.accessibility(shown, highlight: highlight))
        }
    }

    /// The marks in `form`, on one line where `keepsOneLine`, or with the highlight's words free to wrap.
    private func marks(_ form: NameMarksLook.Form, keepsOneLine: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing ?? theme.spacing.xxSmall) {
            ForEach(shown) { kind in
                VerificationBadge(kind)
            }
            if let highlight, form != .checks {
                HighlightLabel(highlight: highlight, showsTitle: form == .whole)
            }
        }
        .fixedSize(horizontal: keepsOneLine, vertical: false)
    }
}

/// Which of the marks after a name show, in what forms, and what VoiceOver hears of them: pure value code, the one
/// owner of "each kind once, in order", which ``ProviderCard``'s checks under the provider's name follow too.
enum NameMarksLook {
    /// How much of the marks shows, widest first.
    enum Form: Hashable {
        /// The checks and the whole highlight, its symbol and words.
        case whole
        /// The checks and the highlight's symbol alone.
        case symbol
        /// The checks alone.
        case checks
    }

    /// The forms the marks may take, widest first, so a narrow line takes the first that fits: the whole marks alone
    /// with no highlight; then the highlight's symbol, where it has one, and then the checks alone.
    static func forms(highlight: Highlight?) -> [Form] {
        guard let highlight else { return [.whole] }
        return highlight.systemImage == nil ? [.whole, .checks] : [.whole, .symbol, .checks]
    }

    /// Each kind of `verifications` once, by its identifier, where it first comes, whatever words a later one has.
    static func shown(_ verifications: [VerificationKind]) -> [VerificationKind] {
        verifications.uniqued(by: \.id)
    }

    /// The words of `shown` kinds, then `highlight`'s, read as one list: nil where there are none.
    static func spoken(_ shown: [VerificationKind], highlight: Highlight?) -> Text? {
        SpokenList.joined(shown.map(\.badgeTitle) + [highlight?.title].compactMap(\.self))
    }

    /// What VoiceOver hears of the marks: one part, the checks' words then the highlight's, such as "Phone verified,
    /// Top rated", whichever form shows; nothing where there are neither.
    static func accessibility(_ shown: [VerificationKind], highlight: Highlight?) -> ViewAccessibility {
        spoken(shown, highlight: highlight).map { .reading(.given($0)) } ?? .hidden
    }
}
