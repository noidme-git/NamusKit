import SwiftUI

/// What a data table is given: its columns, its rows and the units it can show them in.
extension DataTable {
    /// One column of a table: its identity, its title and any picture over the title.
    public struct Column: Sendable, Identifiable {
        /// The column's identity among the table's columns, such as "chest". The log never writes it.
        public var id: String
        /// The column's title, such as "Chest".
        public var title: Text
        /// A picture over the title, such as the product the column holds in a comparison; nil for none. VoiceOver
        /// skips it, since the title names the column.
        public var image: ImageReference?

        /// Creates a column.
        ///
        /// - Parameters:
        ///   - id: The column's identity among the table's columns.
        ///   - title: The column's title.
        ///   - image: A picture over the title; none by default.
        public init(id: String, title: Text, image: ImageReference? = nil) {
            self.id = id
            self.title = title
            self.image = image
        }
    }

    /// One unit the app can show a table's rows in, as the units picker offers it.
    public struct UnitOption: Sendable, Identifiable {
        /// What identifies the unit in the selection, such as "cm". The log never writes it.
        public var id: String
        /// The unit's name in the picker, such as "cm", in the app's words.
        public var title: Text

        /// Creates a unit.
        ///
        /// - Parameters:
        ///   - id: What identifies the unit in the selection.
        ///   - title: The unit's name in the picker, in the app's words.
        public init(id: String, title: Text) {
            self.id = id
            self.title = title
        }
    }

    /// One row of a table: its name, in the first column, and its cells, one for each of the other columns.
    public struct Row: Sendable, Identifiable {
        /// The row's identity among the table's rows.
        public var id: String
        /// The row's name, shown in the first column, such as a size.
        public var header: Text
        /// The row's cells, in the order of the columns after the first; nil for an empty cell, and missing cells at
        /// the end are empty too.
        public var cells: [Text?]
        /// The app's words for what sets the row apart from the others, such as "Values differ" for an attribute
        /// whose values differ in a comparison; nil, the default, for a row like the rest. The row's cells are drawn
        /// in the emphasis text role, on no surface, and VoiceOver reads the words after the row's name; the screen
        /// doesn't show them.
        public var emphasis: Text?

        /// Creates a row.
        ///
        /// - Parameters:
        ///   - id: The row's identity among the table's rows.
        ///   - header: The row's name, shown in the first column.
        ///   - cells: The row's cells, in the order of the columns after the first; nil for an empty cell.
        ///   - emphasis: The app's words for what sets the row apart, which VoiceOver reads after its name; none by
        ///     default.
        public init(id: String, header: Text, cells: [Text?], emphasis: Text? = nil) {
            self.id = id
            self.header = header
            self.cells = cells
            self.emphasis = emphasis
        }
    }
}
