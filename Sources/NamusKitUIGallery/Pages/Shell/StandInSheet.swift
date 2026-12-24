import NamusKitUI
import SwiftUI

/// A stand-in, in a sheet, for a screen of the app's own that the pages don't build, such as its scanner or its help:
/// the screen's title, what it's for as an ``EmptyState``, and Close. Each page that opens one gives its words.
struct StandInSheet: View {
    /// The screen's title, as the button that opens it names it where it's the same act.
    let title: String
    /// What the screen is for, as the empty state's title.
    let heading: String
    /// The empty state's symbol.
    let systemImage: String
    /// What the screen does, in a sentence or two.
    let message: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            EmptyState(
                Text(verbatim: heading),
                systemImage: systemImage,
                description: Text(verbatim: message)
            )
            .navigationTitle(Text(verbatim: title))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String("Close")) {
                        dismiss()
                    }
                }
            }
        }
    }
}
