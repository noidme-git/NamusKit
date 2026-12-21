import Testing

/// Parts that sit side by side, and one under the other at accessibility text sizes, are laid out in one place, the
/// theme's `sideBySideLayout(alignment:spacing:stackedSpacing:stackedAlignment:)`, so every component stacks at the
/// same sizes. A drawing at the Mac's text sizes can't tell which code chose the column, so the rule is read where the
/// kit's sources choose one themselves: a column built in place of a row, in code and not comments or strings.
///
/// Catches a part that builds its own column for a row it stacks; misses one that switches between two stacks with an
/// `if`, which keeps no identity across the change and shows in that part's own tests.
struct SideBySideOwnerTests {
    /// The one file that turns a row into a column.
    static let owner = "Atoms/Layout/SideBySideLayout.swift"

    /// The folders whose files are read: the atoms and the molecules, for now. The organisms and templates join when
    /// the coverage lists widen to them.
    static let checkedFolders: Set<String> = ["Atoms", "Molecules"]

    /// A column built in place of a row: `AnyLayout(VStackLayout(...))`.
    static var ownColumn: Regex<Substring> {
        /AnyLayout\(\s*VStackLayout\(/
    }

    /// InlineNotice chose between a row and a column of its own beside the theme's, so the one place that decides
    /// when parts stack wasn't the only one.
    @Test("No atom or molecule builds its own column for a row it stacks: each stacks through the theme's layout")
    func oneOwner() throws {
        let files = try KitSources.files(withExtension: "swift").filter { file in
            Self.checkedFolders.contains(String(file.path.prefix { $0 != "/" }))
        }
        let owner = try #require(files.first { $0.path == Self.owner })
        #expect(KitSources.code(of: owner.text).contains(Self.ownColumn), "the owner's own column is found")
        let builders = files.filter { file in
            file.path != Self.owner && KitSources.code(of: file.text).contains(Self.ownColumn)
        }.map(\.path)
        #expect(builders.isEmpty, "\(builders)")
    }
}
