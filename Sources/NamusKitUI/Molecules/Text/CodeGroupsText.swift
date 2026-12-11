import SwiftUI

/// A long code in groups of characters, in rows, as people compare or copy it: a safety number, a pairing code, a
/// recovery code.
///
/// The groups are in the theme's body type with every character one width, so the columns line up, and as many sit
/// on a row as fit the width, up to four unless the app asks for another number. A code reads left to right in every
/// language, as digits do, so the groups keep their order in right-to-left layouts, and two people comparing codes on
/// phones in different languages see the same rows. Spaces and line breaks in the code are dropped before it's
/// grouped. Where even one group is wider than the space, as a long group can be at the largest text sizes, it wraps
/// rather than running off the screen.
///
/// ```swift
/// CodeGroupsText(safetyNumber, groupLength: 5)
/// CodeGroupsText(recoveryCode, groupLength: 4, maximumGroupsPerRow: 2, isSelectable: true)
/// ```
///
/// - States: as many groups to a row as the width allows; one group to a row, wrapped, where one doesn't fit;
///   selectable or not.
/// - VoiceOver reads one group at a time, spelling out each character, so a person can move back through the code
///   and check a group again.
///
/// Don't put a secret on screen longer than the person needs it. It only draws, and writes nothing to the log: a
/// code is never logged.
///
/// - Made of: `Text` of each group in a `Grid`, in the body text role with every character one width.
/// - Used by: ``SecurityCodeCard``, and an app's safety numbers, pairing codes and recovery codes.
public struct CodeGroupsText: View {
    private let groups: [String]
    private let maximumGroupsPerRow: Int
    private let isSelectable: Bool

    /// Creates the text of a code.
    ///
    /// - Parameters:
    ///   - code: The code, as characters; spaces and line breaks in it are dropped.
    ///   - groupLength: How many characters make a group; at least one, five by default.
    ///   - maximumGroupsPerRow: The most groups on one row, however wide the space; at least one, four by default.
    ///   - isSelectable: Whether people can select a group's text to copy it; false by default.
    public init(_ code: String, groupLength: Int = 5, maximumGroupsPerRow: Int = 4, isSelectable: Bool = false) {
        groups = CodeGroups.split(code, groupLength: groupLength)
        self.maximumGroupsPerRow = maximumGroupsPerRow
        self.isSelectable = isSelectable
    }

    @Environment(\.resolvedTheme) private var theme

    /// The code.
    public var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(CodeGroups.columnChoices(groupCount: groups.count, maximum: maximumGroupsPerRow), id: \.self) {
                grid(columns: $0)
            }
        }
        .textRole(.body)
        .monospaced()
        .modifier(CodeSelection(isSelectable: isSelectable))
        .environment(\.layoutDirection, .leftToRight)
        .viewAccessibility(CodeGroups.containerAccessibility)
    }

    /// The groups in rows of `columns`. With several to a row, each group keeps its width, so a row too wide doesn't
    /// fit and a row of fewer is tried; with one, the last choice, a group wider than the space wraps.
    private func grid(columns: Int) -> some View {
        Grid(alignment: .leading, horizontalSpacing: theme.spacing.medium, verticalSpacing: theme.spacing.xSmall) {
            ForEach(CodeGroups.rows(count: groups.count, columns: columns), id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { index in
                        Text(verbatim: groups[index])
                            .fixedSize(horizontal: columns > 1, vertical: true)
                            .viewAccessibility(CodeGroups.accessibility(of: groups[index]))
                    }
                }
            }
        }
    }
}

/// How a code is grouped and laid out: pure maths, with no drawing.
enum CodeGroups {
    /// `code` without its spaces and line breaks, in groups of `groupLength` characters, the last perhaps shorter.
    static func split(_ code: String, groupLength: Int) -> [String] {
        let characters = Array(code.filter { !$0.isWhitespace })
        let length = max(groupLength, 1)
        return stride(from: 0, to: characters.count, by: length).map { start in
            String(characters[start..<min(start + length, characters.count)])
        }
    }

    /// The numbers of groups to a row to try, most first: up to `maximum`, and no more than there are groups.
    static func columnChoices(groupCount: Int, maximum: Int) -> [Int] {
        Array((1...max(min(groupCount, maximum), 1)).reversed())
    }

    /// The groups' indexes in rows of `columns`.
    static func rows(count: Int, columns: Int) -> [[Int]] {
        let columns = max(columns, 1)
        return stride(from: 0, to: count, by: columns).map { start in
            Array(start..<min(start + columns, count))
        }
    }

    /// What VoiceOver gets from the code: a group of its groups, each read on its own.
    static let containerAccessibility = ViewAccessibility(element: .container)

    /// What VoiceOver reads for `group`: its characters, one at a time.
    static func accessibility(of group: String) -> ViewAccessibility {
        .reading(.characters(group))
    }
}

/// Lets people select a code's text, or not. Whether a code is selectable is a choice made with the view, not a
/// state it moves between, so the branch it takes never changes for a view.
private struct CodeSelection: ViewModifier {
    let isSelectable: Bool

    func body(content: Content) -> some View {
        if isSelectable {
            content.textSelection(.enabled)
        } else {
            content
        }
    }
}

#Preview("Code groups") {
    ThemesPreview {
        VStack(alignment: .leading) {
            CodeGroupsText("052171390645231098765432109876543210987654321098765432101234", groupLength: 5)
            CodeGroupsText("ab12 cd34 ef56 gh78", groupLength: 4, maximumGroupsPerRow: 2, isSelectable: true)
            CodeGroupsText("ABCDEFGHJKLMNPQR", groupLength: 16)
                .dynamicTypeSize(.accessibility5)
        }
        .frame(width: 280)
    }
}
