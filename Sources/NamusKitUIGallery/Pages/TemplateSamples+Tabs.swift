import NamusKitUI
import SwiftUI

/// The sample of the template whose panes switch with a row of tabs, apart from the view's body so it stays short.
extension TemplateSampleView {
    /// A store's items under its card, which folds away as the items scroll, and its tabs, with a count of reviews.
    var tabbedSample: some View {
        TabbedTemplate(
            selection: .constant("Items"),
            tabs: ["Items", "Categories", "Reviews"],
            counts: ["Reviews": 128]
        ) { tab in
            Text(verbatim: tab)
        } pane: { _ in
            VStack(spacing: 0) {
                ListRow(Text(verbatim: "Linen shirt"), trailing: { Text(verbatim: "₹1,299") })
                ListRow(Text(verbatim: "Cotton stole"), trailing: { Text(verbatim: "₹649") })
                ListRow(Text(verbatim: "Silk saree"), trailing: { Text(verbatim: "₹8,450") })
            }
        } header: {
            ListRow(Text(verbatim: "Handloom store"), subtitle: Text(verbatim: "Pune · Open till 9 pm"))
                .foldsOnScroll()
        }
    }
}
