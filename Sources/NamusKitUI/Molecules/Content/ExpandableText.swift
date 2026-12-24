import NamusKitCore
import SwiftUI

/// Long words cut to a few lines, with a "Read More" button that shows them whole and a "Read Less" button that cuts
/// them again: a product's description, a profile's about, a review.
///
/// ```swift
/// ExpandableText(product.description)
/// ExpandableText(Text(review.body), collapsedLines: 5)
/// ExpandableText(profile.about, isExpanded: $showsAbout)
/// ```
///
/// The button shows only where the words don't fit in `collapsedLines`, at the width and text size they're drawn at,
/// whether they're cut or shown whole. The words are in the body role and the button in the accent, unless the
/// ``ExpandableTextTokens`` say otherwise; whether they show whole can be the app's, through `isExpanded`. The change
/// moves as the theme's motion does. It keeps room above and below its words, the theme's smallest spacing grown with
/// the text, so the marks Devanagari, Tamil and Telugu draw above and below the line stay inside it; at its sides it
/// keeps none, so its words line up with the content around them.
///
/// VoiceOver reads the words whole, cut or not, then the button, "Read More" or "Read Less", which Voice Control
/// answers to. Hardware keyboards and Full Keyboard Access reach the button, which shows the theme's focus ring and
/// takes taps over at least ``HitArea/minimumSize``; disabled, its words turn to the secondary text colour.
///
/// It writes to the log under "ui.expandable-text", at info, each time people show the words whole or cut them again;
/// never the words.
///
/// Don't use it for words people must read before they act, such as terms they agree to: show those whole.
///
/// - Made of: the words in a text role, and a button in ``TextButtonStyle``, inside room for script marks.
/// - Used by: ``AnswerCard``'s answers,
///   ``GeneratedAnswerCard``'s answer,
///   ``FactList``'s words before its facts in a ``ProfileSection``, ``MediaViewer``'s captions,
///   ``PromotionList``'s terms,
///   ``QuestionAnswerRow``'s answers,
///   ``ReviewRow``'s words, and an app's descriptions, profiles and captions.
public struct ExpandableText: View {
    private let text: Text
    private let collapsedLines: Int
    private let isExpanded: Binding<Bool>?

    /// Creates expandable words from a localized string in the app's main bundle.
    public init(_ key: LocalizedStringKey, collapsedLines: Int = 3, isExpanded: Binding<Bool>? = nil) {
        self.init(Text(key), collapsedLines: collapsedLines, isExpanded: isExpanded)
    }

    /// Creates expandable words from a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ resource: LocalizedStringResource, collapsedLines: Int = 3, isExpanded: Binding<Bool>? = nil) {
        self.init(Text(resource), collapsedLines: collapsedLines, isExpanded: isExpanded)
    }

    /// Creates expandable words from a string shown as it is.
    @_disfavoredOverload
    public init<Words: StringProtocol>(_ words: Words, collapsedLines: Int = 3, isExpanded: Binding<Bool>? = nil) {
        self.init(Text(words), collapsedLines: collapsedLines, isExpanded: isExpanded)
    }

    /// Creates expandable words from a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - text: The words.
    ///   - collapsedLines: How many lines show until people read more; at least 1, 3 by default.
    ///   - isExpanded: Whether the words show whole; nil, the default, for the view to keep it.
    public init(_ text: Text, collapsedLines: Int = 3, isExpanded: Binding<Bool>? = nil) {
        self.text = text
        self.collapsedLines = max(collapsedLines, 1)
        self.isExpanded = isExpanded
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var ownIsExpanded = false
    @State private var heights = ExpandableTextHeights()

    /// Whether the words show whole: the app's, or the view's own.
    private var expansion: Binding<Bool> {
        isExpanded ?? $ownIsExpanded
    }

    /// The words, and the button where they don't fit.
    public var body: some View {
        let tokens = theme.components.expandableText
        let isExpanded = expansion.wrappedValue
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            text
                .textRole(tokens.resolvedTextRole)
                .lineLimit(isExpanded ? nil : collapsedLines)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .topLeading) {
                    // The words cut and whole, unseen, at the same width, however they show: whether cutting them
                    // hides any.
                    ZStack(alignment: .topLeading) {
                        measured(lineLimit: collapsedLines, role: tokens.resolvedTextRole) { heights.collapsed = $0 }
                        measured(lineLimit: nil, role: tokens.resolvedTextRole) { heights.whole = $0 }
                    }
                }
            if heights.showsButton {
                Button {
                    Self.toggle(expansion, motion: theme.motion, events: ExpandableTextEvents(log: log))
                } label: {
                    Text(ExpandableTextLook.buttonTitle(isExpanded: isExpanded))
                }
                .buttonStyle(TextButtonStyle(tone: tokens.resolvedActionTone))
            }
        }
        .textMarkRoom(.vertical)
    }

    /// The words in `role`, unseen, cut to `lineLimit` lines or whole where it's nil, at the width they're drawn at:
    /// `measure` gets their height each time it changes.
    private func measured(lineLimit: Int?, role: TextRole, measure: @escaping (CGFloat) -> Void) -> some View {
        text
            .textRole(role)
            .lineLimit(lineLimit)
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measure($0) }
    }

    /// What the button does: writes whether people showed the words whole or cut them, then turns `isExpanded`
    /// over, in the standard motion of `motion`.
    static func toggle(_ isExpanded: Binding<Bool>, motion: Theme.MotionStyle, events: ExpandableTextEvents) {
        if isExpanded.wrappedValue {
            events.collapsed()
        } else {
            events.expanded()
        }
        withAnimation(motion.animation(.standard)) {
            isExpanded.wrappedValue.toggle()
        }
    }
}

/// The heights of expandable words cut to their lines and whole, from which it decides whether cutting them hides any.
struct ExpandableTextHeights: Equatable {
    /// How much taller than the cut words the whole words must be for cutting to hide some, in points: more than a
    /// rounding.
    static let tolerance: CGFloat = 1

    /// The words' height cut to their lines.
    var collapsed: CGFloat = 0
    /// The whole words' height.
    var whole: CGFloat = 0

    /// Whether the button shows: where cutting the words to their lines hides some, whether they show cut or whole, so
    /// "Read Less" never shows for words it wouldn't cut.
    var showsButton: Bool {
        whole > collapsed + Self.tolerance
    }
}

/// The words of expandable text's button: pure value code, which writes nothing to the log.
enum ExpandableTextLook {
    /// "Read More" while the words are cut, "Read Less" while they show whole.
    static func buttonTitle(isExpanded: Bool) -> LocalizedStringResource {
        isExpanded
            ? LocalizedStringResource(
                "Read Less",
                bundle: #bundle,
                comment: "The button under a description or review shown whole: it cuts it back to a few lines."
            )
            : LocalizedStringResource(
                "Read More",
                bundle: #bundle,
                comment: "The button under a description or review cut to a few lines: it shows the words whole."
            )
    }
}

/// What expandable text writes to the log, under "ui.expandable-text": each time people show the words whole or cut
/// them again. Never the words.
struct ExpandableTextEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.expandable-text"

    /// Events written to `log`, under expandable text's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// People showed the words whole.
    func expanded() {
        log.info("expanded")
    }

    /// People cut the words to a few lines again.
    func collapsed() {
        log.info("collapsed")
    }
}

#Preview("Expandable text") {
    let words = String(repeating: "Soft cotton, cut for an easy fit, with a pocket at the chest. ", count: 6)
    ThemesPreview {
        ExpandableText(words)
            .frame(width: 260)
        ExpandableText(words, isExpanded: .constant(true))
            .frame(width: 260)
        ExpandableText(String("Fits on one line."))
            .frame(width: 260)
    }
}
