import NamusKitUITesting
import Testing

/// Parts that sit side by side, and one under the other at accessibility text sizes, are laid out in one place, the
/// theme's `sideBySideLayout(alignment:spacing:stackedSpacing:stackedAlignment:)`, so every component stacks at the
/// same sizes. A drawing at the Mac's text sizes can't tell which code chose the column, so the rule is read where the
/// kit's sources, at every level, choose one themselves: a column built in place of a row, in code and not comments
/// or strings.
///
/// Catches a part that builds an `AnyLayout` column of its own; misses one that switches between two stacks with an
/// `if`, which keeps no identity across the change and shows in that part's own tests. One part does so on purpose:
/// `ScaleIndicator`'s words, whose row spreads them across the line, each in a frame of its own aligned to its place
/// on the scale, while its column drops those frames and sets the words under one another. That isn't one set of
/// parts laid out two ways, so it isn't the theme's layout; when they stack is still the theme's, `stacksContent`.
struct SideBySideOwnerTests {
    /// The one file that turns a row into a column.
    static let owner = "Atoms/Layout/SideBySideLayout.swift"

    /// A column built in place of a row: `AnyLayout(VStackLayout(...))`.
    static var ownColumn: Regex<Substring> {
        /AnyLayout\(\s*VStackLayout\(/
    }

    /// InlineNotice chose between a row and a column of its own beside the theme's, so the one place that decides
    /// when parts stack wasn't the only one. Then the voice clip player and the ongoing bar did too, while only the
    /// atoms and the molecules were read; the bar chose by the text size itself, in a helper of its own.
    @Test("No component, at any level, builds an AnyLayout column of its own beside the theme's")
    func oneOwner() throws {
        let files = try KitSources.files(withExtension: "swift")
        let owner = try #require(files.first { $0.path == Self.owner })
        #expect(KitSources.code(of: owner.text).contains(Self.ownColumn), "the owner's own column is found")
        try #require(files.contains { $0.path.hasPrefix("Organisms/") }, "the organisms are read")
        try #require(files.contains { $0.path.hasPrefix("Templates/") }, "the templates are read")
        let builders = files.filter { file in
            file.path != Self.owner && KitSources.code(of: file.text).contains(Self.ownColumn)
        }.map(\.path)
        #expect(builders.isEmpty, "\(builders)")
    }
}
