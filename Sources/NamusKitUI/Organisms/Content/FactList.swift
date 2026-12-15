import NamusKitCore
import SwiftUI

/// A titled card of facts, such as a product's specifications, a profile's details or a listing's legal details, that
/// can show only its first few until a person asks for all of them.
///
/// Each fact is a ``FactRow``, label and value, divided from the next by a separator; a concealed fact reads as hidden,
/// as its row does. With a `collapsedCount`, only that many show at first, and the header offers "Show all", which
/// reveals the rest, in the theme's standard motion, for as long as the list shows. The list keeps the order the app
/// gives: the kit never sorts, drops or adds a fact.
///
/// ```swift
/// FactList("Specifications", facts: specifications, collapsedCount: 6)
/// FactList("Product details", facts: declarations)
/// ```
///
/// - States: every fact shown; collapsed, with "Show all"; facts concealed.
/// - Interactions: "Show all" reveals the facts beyond `collapsedCount`.
///
/// VoiceOver reads the title as a heading, then each fact as one element, its label then its value, or "Hidden"; "Show
/// all" is a button in the header, which goes once it's used, so VoiceOver moves on to the first fact it revealed. The
/// facts wrap rather than being cut short, and at the accessibility text sizes each value goes under its label. Its
/// padding and row spacing come from ``FactListTokens``.
///
/// It writes to the log under "ui.fact-list": at info a person showing all, and at debug how many facts that revealed.
/// Never a label or a value.
///
/// Don't use it for rows people act on, such as settings: those are ``ListRow``s. Don't use it for a price breakdown,
/// whose total stands apart: that's a ``PriceBreakdown``.
///
/// - Made of: a ``SectionHeader``, a ``FactRow`` for each fact shown, ``Separator``s between them, on the card
///   `surface(_:)`; in a ``ProfileSection``, an ``ExpandableText`` before the facts and a button in the
///   ``SecondaryButtonStyle`` after them.
/// - Used by: ``ProfileSection``, and an app's product details, profiles and listings.
public struct FactList: View {
    private let title: Text
    private let facts: [Fact]
    private let collapsedCount: Int?
    /// Words before the facts, such as a person's own about a part of their profile; none in a list of facts alone.
    private let intro: Text?
    /// The button after the facts, such as one that asks for the hidden ones; none in a list of facts alone.
    private let footer: FactListFooter?

    /// Creates a list of facts titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the facts are, such as "Specifications".
    ///   - facts: The facts, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all; nil, the default, for all of them.
    public init(_ titleKey: LocalizedStringKey, facts: [Fact], collapsedCount: Int? = nil) {
        self.init(Text(titleKey), facts: facts, collapsedCount: collapsedCount)
    }

    /// Creates a list of facts titled by a localized string resource.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, facts: [Fact], collapsedCount: Int? = nil) {
        self.init(Text(titleResource), facts: facts, collapsedCount: collapsedCount)
    }

    /// Creates a list of facts titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, facts: [Fact], collapsedCount: Int? = nil) {
        self.init(Text(title), facts: facts, collapsedCount: collapsedCount)
    }

    /// Creates a list of facts titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the facts are.
    ///   - facts: The facts, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all; nil, the default, for all of them.
    public init(_ title: Text, facts: [Fact], collapsedCount: Int? = nil) {
        self.init(title, intro: nil, facts: facts, collapsedCount: collapsedCount, footer: nil)
    }

    /// Creates a list of facts with words before them and a button after them, as a ``ProfileSection`` shows a part of
    /// a person's profile: their own words, the facts, and a way to ask for the hidden ones.
    ///
    /// - Parameters:
    ///   - title: What the facts are.
    ///   - intro: Words before the facts, which open to their full length; none for the facts alone.
    ///   - facts: The facts, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all; nil, the default, for all of them.
    ///   - footer: The button after the facts; none for no button.
    init(_ title: Text, intro: Text?, facts: [Fact], collapsedCount: Int? = nil, footer: FactListFooter?) {
        self.title = title
        self.intro = intro
        self.facts = facts
        self.collapsedCount = collapsedCount
        self.footer = footer
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isShowingAll = false
    /// The fact VoiceOver is moved to: the first one "Show all" revealed, as the button goes.
    @AccessibilityFocusState private var focusedFact: Fact.ID?

    /// The list.
    public var body: some View {
        let metrics = FactListMetrics(theme.components.factList, in: theme)
        let hidden = FactListLook.hiddenCount(facts, collapsedCount: collapsedCount, isShowingAll: isShowingAll)
        VStack(alignment: .leading, spacing: metrics.rowSpacing) {
            SectionHeader(title, actionTitle: hidden > 0 ? Text(FactListLook.showAllWords) : nil) {
                FactListLook.showAll(
                    $isShowingAll,
                    revealing: hidden,
                    motion: theme.motion,
                    events: FactListEvents(log: log)
                )
            }
            if let intro {
                ExpandableText(intro)
            }
            let shown = FactListLook.shown(facts, collapsedCount: collapsedCount, isShowingAll: isShowingAll)
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, fact in
                if index > 0 || intro != nil {
                    Separator()
                }
                FactRow(fact)
                    .accessibilityFocused($focusedFact, equals: fact.id)
            }
            if let footer {
                Button(action: footer.action) {
                    footer.title
                }
                .buttonStyle(.secondary)
                .disabled(!footer.isEnabled)
            }
        }
        .padding(metrics.padding)
        .surface(.card)
        .onChange(of: isShowingAll) { _, isShowingAll in
            guard isShowingAll else { return }
            focusedFact = FactListLook.firstRevealed(facts, collapsedCount: collapsedCount)
        }
    }
}

/// The button after a list's facts: its words, whether it takes taps, and what a tap does.
struct FactListFooter {
    /// What the button says.
    let title: Text
    /// Whether it takes taps: a way forward already taken, which waits on someone else, doesn't.
    let isEnabled: Bool
    /// What a tap does.
    let action: () -> Void
}

/// Which facts a list shows, and what showing all of them does.
enum FactListLook {
    /// "Show all": the header's button that reveals every fact.
    static var showAllWords: LocalizedStringResource {
        LocalizedStringResource(
            "Show all",
            bundle: #bundle,
            comment: "The button above a list of facts, such as specifications, that shows the ones hidden at first."
        )
    }

    /// The facts shown: the first `collapsedCount` of `facts` until a person shows all, else every one.
    static func shown(_ facts: [Fact], collapsedCount: Int?, isShowingAll: Bool) -> ArraySlice<Fact> {
        guard let collapsedCount, !isShowingAll else { return facts[...] }
        return facts.prefix(max(collapsedCount, 0))
    }

    /// How many of `facts` aren't shown yet.
    static func hiddenCount(_ facts: [Fact], collapsedCount: Int?, isShowingAll: Bool) -> Int {
        facts.count - shown(facts, collapsedCount: collapsedCount, isShowingAll: isShowingAll).count
    }

    /// The fact VoiceOver moves to once "Show all" reveals the rest: the first that was hidden, since the button that
    /// held the focus goes; nil where none was.
    static func firstRevealed(_ facts: [Fact], collapsedCount: Int?) -> Fact.ID? {
        let shownCollapsed = shown(facts, collapsedCount: collapsedCount, isShowingAll: false).count
        return facts.indices.contains(shownCollapsed) ? facts[shownCollapsed].id : nil
    }

    /// What "Show all" does: writes it, and how many facts it reveals, then shows them all in the standard motion of
    /// `motion`.
    static func showAll(
        _ isShowingAll: Binding<Bool>,
        revealing count: Int,
        motion: Theme.MotionStyle,
        events: FactListEvents
    ) {
        events.showAll(revealing: count)
        withAnimation(motion.animation(.standard)) {
            isShowingAll.wrappedValue = true
        }
    }
}

/// A fact list's spacing where it's drawn: its tokens over the theme's.
struct FactListMetrics: Hashable {
    /// The space around the header and the rows, inside the card.
    let padding: CGFloat
    /// The space between the header and each row, either side of the separators.
    let rowSpacing: CGFloat

    /// The metrics of a fact list with `tokens` in `theme`.
    init(_ tokens: FactListTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        rowSpacing = TokenSafety.spacing(tokens.rowSpacing, in: theme, standard: theme.spacing.small)
    }
}

/// What a fact list writes to the log, under "ui.fact-list": a person showing all its facts, and how many that
/// revealed. Never a label or a value.
struct FactListEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.fact-list"

    /// Events written to `log`, under the fact list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person showed all the facts, revealing `count` hidden until then.
    func showAll(revealing count: Int) {
        log.info("showAll")
        log.debug("revealed count=\(count)")
    }
}

#Preview("Fact list") {
    let facts = (1...8).map { index in
        Fact(id: "\(index)", label: Text(verbatim: "Spec \(index)"), value: .shown(Text(verbatim: "Value \(index)")))
    }
    ThemesPreview {
        FactList(String("Specifications"), facts: facts, collapsedCount: 3)
            .frame(width: 300)
    }
}
