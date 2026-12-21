import SwiftUI

/// Where a template's content is scrolled: how far down from its top, past its insets, and how far it can go. Pure
/// value code, read from the scroll view's geometry.
struct TemplateScroll: Hashable {
    /// How far the content is scrolled from its top, in points: 0 at the top, below 0 in a bounce past it.
    let offset: CGFloat
    /// The furthest the content scrolls, in points: past it is a bounce at the end, and 0 or less for content no
    /// taller than its scroll view.
    let extent: CGFloat

    /// A scroll `offset` points from the top of content that scrolls `extent` points.
    init(offset: CGFloat, extent: CGFloat) {
        self.offset = offset
        self.extent = extent
    }

    /// Where `geometry`'s content is scrolled, counted from the top of its content, past its insets.
    init(_ geometry: ScrollGeometry) {
        let insets = geometry.contentInsets
        offset = geometry.contentOffset.y + insets.top
        extent = geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height
    }
}

/// Whether a screen's folding parts are folded, as people scroll its content: they fold once people have scrolled
/// `travel` down from where they last turned, and come back once they've scrolled `travel` back up, or reached the top.
/// A bounce past either end changes nothing, and content that doesn't scroll never folds. Pure value code.
struct TemplateChromeFold: Hashable {
    /// Whether the folding parts are folded.
    private(set) var isFolded = false
    /// Where the scroll last turned: the lowest offset while the parts show, the highest while they're folded.
    private var turn: CGFloat = 0

    /// Follows the content to `scroll`, folding or bringing back the parts once it has gone `travel` from its turn.
    mutating func follow(_ scroll: TemplateScroll, travel: CGFloat) {
        guard scroll.extent > 0, scroll.offset > 0 else {
            isFolded = false
            turn = 0
            return
        }
        guard scroll.offset <= scroll.extent else { return }
        if isFolded {
            turn = max(turn, scroll.offset)
            if scroll.offset < turn - travel {
                isFolded = false
                turn = scroll.offset
            }
        } else {
            turn = min(turn, scroll.offset)
            if scroll.offset > turn + travel {
                isFolded = true
                turn = scroll.offset
            }
        }
    }
}

/// A screen's chrome that follows the scroll: when it may move, whether its bar shows, and whether a marker has gone.
/// Pure value code.
enum TemplateChromeLook {
    /// Whether the chrome moves: only where the theme's `motion` isn't reduced, as it is under Reduce Motion, and while
    /// VoiceOver is off, so nothing moves away from someone who can't see it go.
    static func moves(motion: Theme.MotionStyle, isVoiceOverRunning: Bool) -> Bool {
        !motion.fadesTransitions && !isVoiceOverRunning
    }

    /// Whether the screen's bottom bar shows: unless a marker holds it (`isHeld`) where the chrome moves.
    static func showsBar(isHeld: Bool, chromeMoves: Bool) -> Bool {
        !isHeld || !chromeMoves
    }

    /// Whether a marker whose foot is at `foot`, in its scroll view's space, has scrolled away above its top.
    static func hasScrolledPast(foot: CGFloat) -> Bool {
        foot <= 0
    }
}

/// Follows the scroll of the content's scroll view, where the screen has a part that folds (`isOn`), folding it as
/// people scroll down and bringing it back as they scroll up. Where nothing folds it reads no scroll, so it costs a
/// screen nothing.
struct TemplateFoldReader: ViewModifier {
    let isOn: Bool
    /// How far people scroll one way before the parts follow.
    let travel: CGFloat
    @Binding var isFolded: Bool

    /// The fold as it follows the scroll, kept where the scroll's every step doesn't draw the screen anew: only a
    /// change of `isFolded` does.
    @State private var fold = TemplateFoldBox()

    func body(content: Content) -> some View {
        if isOn {
            content.onScrollGeometryChange(for: TemplateScroll.self) { geometry in
                TemplateScroll(geometry)
            } action: { _, scroll in
                fold.value.follow(scroll, travel: travel)
                if fold.value.isFolded != isFolded {
                    isFolded = fold.value.isFolded
                }
            }
        } else {
            content
        }
    }
}

/// A fold kept by reference, so following each step of the scroll draws nothing.
@MainActor
private final class TemplateFoldBox {
    var value = TemplateChromeFold()
}

/// A part of the top bar that folds: while folded it takes no room, sliding up under the parts above it as its room
/// goes, and VoiceOver, Voice Control and taps skip it.
struct TemplateFoldingPart: ViewModifier {
    let isFolded: Bool

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: isFolded ? 0 : nil, alignment: .bottom)
            .clipped()
            .opacity(isFolded ? 0 : 1)
            .allowsHitTesting(!isFolded)
            .viewAccessibility(isFolded ? .hidden : ViewAccessibility())
    }
}

extension TemplateEvents {
    /// The screen's folding parts folded away (`isFolded`) or came back, as people scrolled: once each time it changes.
    func chrome(isFolded: Bool) {
        log.debug("chrome state=\(public: isFolded ? "folded" : "shown")")
    }

    /// The screen's bottom bar, held back by a marker in its content, came in as the marker scrolled away.
    func barShown() {
        log.debug("barShown")
    }
}
