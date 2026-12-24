#if os(macOS)
import AppKit
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The list's selection through the drawn `List`, in a window, where the Mac backs it with an outline view: the rows
/// the app holds as chosen are the ones the list shows chosen, and a row people choose reaches the app by its
/// `ForEach` identifier, in a section or out of one, only while the app says the list is editing.
extension ListTemplateTests {
    @Test("While editing, the list shows the row the app holds as chosen, and rows people choose reach the app by id")
    func drawnChoiceWhileEditing() throws {
        let chosen = ChosenRows()
        chosen.ids = [12]
        let list = try DrawnRowChoice(isEditing: true, chosen: chosen)
        defer { list.close() }
        let shown = list.rowsShownChosen
        try #require(shown.count == 1, "the row of id 12, and nothing else")
        list.choose(list.allRows)
        #expect(chosen.ids == [10, 11, 12, 13], "every row of the app's, never the pinned row or a section's header")
        list.choose(shown)
        #expect(chosen.ids == [12], "the row the list showed for 12 is 12's")
    }

    @Test("Outside editing, the list shows no row chosen, and a row people choose never reaches the app's selection")
    func noDrawnChoiceOutsideEditing() throws {
        let chosen = ChosenRows()
        chosen.ids = [12]
        let list = try DrawnRowChoice(isEditing: false, chosen: chosen)
        defer { list.close() }
        #expect(list.rowsShownChosen.isEmpty)
        list.choose(list.allRows)
        #expect(chosen.ids == [12])
    }
}

/// A list template of four rows, two in a section under a header and two out of one, after a pinned row, drawn in a
/// window with the app's selection held in `chosen`; people choose its rows as a click does.
@MainActor
private struct DrawnRowChoice {
    private let window: WindowedView
    private let outline: NSOutlineView

    init(isEditing: Bool, chosen: ChosenRows) throws {
        let selection = Binding(get: { chosen.ids }, set: { chosen.ids = $0 })
        let list = ListTemplate(selection: selection, isEditing: isEditing) {
            Section {
                ForEach([10, 11], id: \.self) { order in Text(verbatim: "Order \(order)") }
            } header: {
                Text(verbatim: "Today")
            }
            ForEach([12, 13], id: \.self) { order in Text(verbatim: "Order \(order)") }
        } pinnedRows: {
            Text(verbatim: "Archived")
        }
        let host = NSHostingView(rootView: list.frame(width: 390, height: 640).theme(.solid))
        window = WindowedView(host: host, size: CGSize(width: 390, height: 640))
        outline = try #require(host.outlineView, "the Mac's List is an outline view")
    }

    /// The rows the list shows chosen, by their place in the outline.
    var rowsShownChosen: IndexSet {
        outline.selectedRowIndexes
    }

    /// Every row the outline holds: the pinned row, the section's header and the app's rows.
    var allRows: IndexSet {
        IndexSet(integersIn: 0..<outline.numberOfRows)
    }

    /// Chooses `rows`, as a click does: the list keeps those it lets people choose, selects them and is told.
    func choose(_ rows: IndexSet) {
        let allowed = outline.delegate?.outlineView?(outline, selectionIndexesForProposedSelection: rows) ?? rows
        outline.selectRowIndexes(allowed, byExtendingSelection: false)
        NotificationCenter.default.post(name: NSOutlineView.selectionDidChangeNotification, object: outline)
        window.settle()
    }

    /// Takes the list out of its window.
    func close() {
        window.close()
    }
}

extension NSView {
    /// The first outline view in this view's tree, nearest first.
    fileprivate var outlineView: NSOutlineView? {
        var views: [NSView] = [self]
        while !views.isEmpty {
            let view = views.removeFirst()
            if let outline = view as? NSOutlineView {
                return outline
            }
            views += view.subviews
        }
        return nil
    }
}
#endif
