import SwiftUI

/// A bar pinned to an edge of a template's screen, kept within the room the screen leaves it: drawn as it is while it
/// fits, and in a scroll view that room tall where it's taller, as a bar grown with large text on a short screen is,
/// so it never pushes the screen's other parts off the screen.
///
/// The one owner of how a pinned bar yields: ``TemplateStage`` keeps its top bar to the room its bottom bar leaves, so
/// a call's header never pushes its controls off the screen. The bar is drawn once, as itself while it fits, so it
/// keeps its state and its surface reaches into the screen's safe area as before; a bar that outgrows its room is drawn
/// anew in the scroll view, and reads its height there each time it's laid out, so it comes back out once it fits
/// again. In either form it's laid out at its own height, never squeezed into the room, so words that don't fit are
/// scrolled to rather than cut short, and a bar that takes whatever height it's offered can't swing between the forms.
/// Drawn anew as it changes form, it's for chrome people don't type in, such as a header: never a bar that holds a
/// field, as a conversation's composer does, which would lose its draft and its keyboard as the room shrinks.
struct TemplateBarRoom<Bar: View>: View {
    private let room: CGFloat?
    private let bar: Bar

    /// `bar`, kept within `room` points; nil while the screen hasn't measured its room, for all the bar asks.
    init(room: CGFloat?, @ViewBuilder bar: () -> Bar) {
        self.room = room
        self.bar = bar()
    }

    /// The bar's height as last laid out, at its own height in either form.
    @State private var height: CGFloat = 0

    var body: some View {
        if let room, TemplateBarRoomLook.scrolls(height: height, room: room) {
            ScrollView {
                measured
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: room)
        } else {
            measured
        }
    }

    /// The bar at its own height, reading it as it's laid out.
    private var measured: some View {
        bar.fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                self.height = height
            }
    }
}

/// A pinned bar's rule: when it scrolls in its room. Pure value code.
enum TemplateBarRoomLook {
    /// Whether a bar `height` points tall scrolls in `room`: where it's taller by more than the half point a layout
    /// rounds to, so a bar that fits to the pixel stays as it is.
    static func scrolls(height: CGFloat, room: CGFloat) -> Bool {
        height > max(room, 0) + 0.5
    }
}
