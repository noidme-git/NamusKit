import NamusKitCore
import SwiftUI

/// What stands for a list's rows while they load: rows of two lines of blocks, the second half as long, at the
/// row height of the theme's density, as many as fill the screen.
struct ListTemplatePlaceholder: View {
    let inset: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<ListTemplateLook.placeholderRows, id: \.self) { _ in
                VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                    SkeletonBlock()
                    HStack(spacing: 0) {
                        SkeletonBlock()
                        Spacer(minLength: 0)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, theme.spacing.medium)
                .frame(minHeight: theme.density.minimumRowHeight)
                .padding(.horizontal, inset)
            }
        }
    }
}

/// A list's rules: how its rows are counted, when people choose them, and how many placeholder rows stand for them.
enum ListTemplateLook {
    /// How many placeholder rows stand for the rows while they load: more than a phone's screen shows.
    static let placeholderRows = 12

    /// The rows' `selection` as the list takes it: the app's while it says the list `isEditing`, none otherwise, so a
    /// tap on a row outside editing runs the row's own action and never chooses it.
    static func selection<Value: Hashable>(
        _ selection: Binding<Set<Value>>?,
        isEditing: Bool
    ) -> Binding<Set<Value>>? {
        isEditing ? selection : nil
    }

    /// How many rows a list shows, from the number in each of its sections: the app's rows, not the pinned rows, the
    /// header or the summary.
    static func rowCount(_ sectionCounts: [Int]) -> Int {
        sectionCounts.reduce(0, +)
    }
}

/// What a list template writes to the log, under "ui.list-template": the entries every template writes, and the
/// number of rows it shows, as it appears and each time it changes.
struct ListTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.list-template"

    let log: Log

    /// Events written to `log`, under the list template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The list shows `count` rows, not counting its pinned rows, header and summary.
    func rowCount(_ count: Int) {
        log.debug("rowCount count=\(count)")
    }
}
