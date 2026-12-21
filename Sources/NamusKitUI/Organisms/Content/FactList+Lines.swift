import SwiftUI

extension FactList {
    /// Creates a list of lines titled by a localized string from the app's main bundle: the app's words alone, each
    /// after a bullet, such as a product's highlights.
    ///
    /// - Parameters:
    ///   - titleKey: What the lines are, such as "Highlights".
    ///   - lines: The lines, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all; nil, the default, for all of them.
    public init(_ titleKey: LocalizedStringKey, lines: [Text], collapsedCount: Int? = nil) {
        self.init(Text(titleKey), lines: lines, collapsedCount: collapsedCount)
    }

    /// Creates a list of lines titled by a localized string resource.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, lines: [Text], collapsedCount: Int? = nil) {
        self.init(Text(titleResource), lines: lines, collapsedCount: collapsedCount)
    }

    /// Creates a list of lines titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, lines: [Text], collapsedCount: Int? = nil) {
        self.init(Text(title), lines: lines, collapsedCount: collapsedCount)
    }

    /// Creates a list of lines titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the lines are.
    ///   - lines: The lines, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all; nil, the default, for all of them.
    public init(_ title: Text, lines: [Text], collapsedCount: Int? = nil) {
        self.init(title, intro: nil, rows: FactListRow.lines(lines), collapsedCount: collapsedCount, footer: nil)
    }
}

/// One row of a fact list: a fact, with its label and value, or a line of words alone, known by its place.
enum FactListRow: Identifiable {
    /// A fact: its label and its value.
    case fact(Fact)
    /// The app's words alone, at their place in the list, from 0.
    case line(Text, index: Int)

    /// Who a row is, as the list keeps it: its fact's identifier, or a line's place, since the app gives lines as
    /// words alone and replaces them whole. A place is safe only while a line holds no state of its own: a line that
    /// kept any, such as being open, would need an identifier from the app, as a fact has.
    enum Identity: Hashable {
        case fact(Fact.ID)
        case line(Int)
    }

    /// The row's identity.
    var id: Identity {
        switch self {
        case .fact(let fact): .fact(fact.id)
        case .line(_, let index): .line(index)
        }
    }

    /// `facts`, as rows.
    static func facts(_ facts: [Fact]) -> [FactListRow] {
        facts.map(FactListRow.fact)
    }

    /// `lines`, as rows, each at its place.
    static func lines(_ lines: [Text]) -> [FactListRow] {
        lines.enumerated().map { index, line in .line(line, index: index) }
    }
}

/// One line of a fact list: a bullet, then the app's words, which wrap rather than being cut short. VoiceOver reads
/// the words as one element, without the bullet.
struct FactListLine: View {
    private let line: Text

    /// The line showing `line`.
    init(_ line: Text) {
        self.line = line
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            Text(verbatim: FactListLook.bullet)
                .textLook(FactListLook.bulletLook)
                .viewAccessibility(.hidden)
            line
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
        .textMarkRoom()
        .viewAccessibility(FactListLook.lineAccessibility)
    }
}

extension FactListLook {
    /// The mark before each line's words.
    static let bullet = "\u{2022}"

    /// The bullet's look: the body's size, in the quieter text colour, so the words lead.
    static let bulletLook = TextLook(.body, coloring: .secondary)

    /// What VoiceOver hears of a line: one element, its words, without the bullet, which is hidden.
    static let lineAccessibility = ViewAccessibility(element: .combined)
}

#Preview("Fact list of lines") {
    let lines = ["Noise cancelling", "30-hour battery", "Folds flat", "Two devices at once"].map { Text(verbatim: $0) }
    ThemesPreview {
        FactList(String("Highlights"), lines: lines, collapsedCount: 3)
            .frame(width: 300)
    }
}
