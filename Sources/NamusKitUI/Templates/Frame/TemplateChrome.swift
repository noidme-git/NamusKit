import SwiftUI

/// Where a template's content is scrolled: where its scroll view holds it, how far down that is from its top, past its
/// insets, how far it can go, and the room the scroll view gives it. Pure value code, read from the scroll view's
/// geometry.
struct TemplateScroll: Hashable {
    /// The room a scroll view gives its content: its own height and the insets at its top and bottom, which a top bar's
    /// part folding away or coming back changes, and people's scrolling doesn't.
    struct Room: Hashable {
        /// The scroll view's height, in points.
        var height: CGFloat = 0
        /// The inset at the content's top, in points.
        var top: CGFloat = 0
        /// The inset at the content's bottom, in points.
        var bottom: CGFloat = 0
    }

    /// Where the scroll view holds its content, in its own points: what people's scrolling moves, and a change of the
    /// insets around the content, such as a top bar's part folding away, doesn't.
    let position: CGFloat
    /// How far the content is scrolled from its top, past the insets it has now, in points: 0 at the top, below 0 in a
    /// bounce past it.
    let offset: CGFloat
    /// The furthest the content scrolls, in points: past it is a bounce at the end, and 0 or less for content no
    /// taller than its scroll view.
    let extent: CGFloat
    /// The room the scroll view gives the content as it reads.
    let room: Room

    /// A scroll `offset` points from the top of content that scrolls `extent` points, held at `position` in `room`: by
    /// default the offset, as under no inset, in a room that doesn't change.
    init(offset: CGFloat, extent: CGFloat, position: CGFloat? = nil, room: Room = Room()) {
        self.position = position ?? offset
        self.offset = offset
        self.extent = extent
        self.room = room
    }

    /// Where `geometry`'s content is scrolled, counted from the top of its content, past its insets.
    init(_ geometry: ScrollGeometry) {
        let insets = geometry.contentInsets
        position = geometry.contentOffset.y
        offset = geometry.contentOffset.y + insets.top
        extent = geometry.contentSize.height + insets.top + insets.bottom - geometry.containerSize.height
        room = Room(height: geometry.containerSize.height, top: insets.top, bottom: insets.bottom)
    }
}

/// Whether a screen's folding parts are folded, as people scroll its content: they fold once people have scrolled
/// `travel` down from where they last turned, and the content has gone past the parts' own height, so its top never
/// shows under them folded; they come back once people have scrolled `travel` back up, or reached the top. A bounce
/// past either end changes nothing, and content that doesn't scroll never folds.
///
/// It follows where the scroll view holds the content, which people's scrolling moves, and only while the room the
/// scroll view gives the content stays the same. The room a fold frees or takes back changes the scroll view's inset or
/// its height, and with them how far down the content reads, or, for content held to its end, where the scroll view
/// holds it; the fold starts again from there, so its own change never folds the parts or brings them back. Pure value
/// code.
struct TemplateChromeFold: Hashable {
    /// Whether the folding parts are folded.
    private(set) var isFolded = false
    /// Where the scroll last turned, as the scroll view holds the content: the nearest the top it has been while the
    /// parts show, the furthest down while they're folded.
    private var turn: CGFloat = 0
    /// The room the scroll view gave the content at the last reading, none before the first.
    private var room: TemplateScroll.Room?

    /// Follows the content to `scroll`, folding or bringing back parts `foldingHeight` tall once it has gone `travel`
    /// from its turn.
    mutating func follow(_ scroll: TemplateScroll, travel: CGFloat, foldingHeight: CGFloat) {
        let lastRoom = room
        room = scroll.room
        guard scroll.extent > 0, scroll.offset > 0 else {
            isFolded = false
            turn = scroll.position
            return
        }
        guard lastRoom == nil || lastRoom == scroll.room else {
            turn = scroll.position
            return
        }
        guard scroll.offset <= scroll.extent else { return }
        if isFolded {
            turn = max(turn, scroll.position)
            if scroll.position < turn - travel {
                isFolded = false
                turn = scroll.position
            }
        } else {
            turn = min(turn, scroll.position)
            if scroll.position > turn + travel, scroll.offset > foldingHeight {
                isFolded = true
                turn = scroll.position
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
/// people scroll down and bringing it back as they scroll up. It stays on the content whether a part folds or not, so
/// a part coming or going never draws the content anew, and where none folds it reads nothing of the scroll and the
/// fold starts again, shown.
struct TemplateFoldReader: ViewModifier {
    let isOn: Bool
    /// How far people scroll one way before the parts follow.
    let travel: CGFloat
    /// How tall the folding parts are while they show.
    let foldingHeight: CGFloat
    @Binding var isFolded: Bool

    /// The fold as it follows the scroll, kept where the scroll's every step doesn't draw the screen anew: only a
    /// change of `isFolded` does.
    @State private var fold = ScrollReadingBox(TemplateChromeFold())

    func body(content: Content) -> some View {
        let isOn = isOn
        content
            .onScrollGeometryChange(for: TemplateScroll?.self) { geometry in
                isOn ? TemplateScroll(geometry) : nil
            } action: { _, scroll in
                guard let scroll else { return }
                fold.value.follow(scroll, travel: travel, foldingHeight: foldingHeight)
                if fold.value.isFolded != isFolded {
                    isFolded = fold.value.isFolded
                }
            }
            .onChange(of: isOn) { _, isOn in
                guard !isOn else { return }
                fold.value = TemplateChromeFold()
                isFolded = false
            }
    }
}

/// A part of the top bar that folds: while folded it takes no room, sliding up under the parts above it as its room
/// goes, and VoiceOver, Voice Control and taps skip it. It hands up the height it takes while it shows, folded or not,
/// so the screen knows how far the content must go before it folds.
struct TemplateFoldingPart: ViewModifier {
    let isFolded: Bool

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .preference(key: TemplateFoldingHeight.self, value: proxy.size.height)
                }
            }
            .frame(height: isFolded ? 0 : nil, alignment: .bottom)
            .clipped()
            .opacity(isFolded ? 0 : 1)
            .allowsHitTesting(!isFolded)
            .viewAccessibility(isFolded ? .hidden : ViewAccessibility())
    }
}

/// How tall a top bar's folding parts are while they show, together: the room their fold frees.
struct TemplateFoldingHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value += nextValue()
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
