import SwiftUI

/// The index at the trailing edge of a long list, such as its letters from A to Z: each entry's words from the top, in
/// the accent's text colour. A tap or a drag along it jumps to the entry under the finger, with the theme's selection
/// haptic at each new one; VoiceOver reads it as one adjustable element, "Index", whose value is the entry the list is
/// at, as the list says, which follows a person's scrolling too, and a swipe up or down jumps to the next or the one
/// before.
///
/// It shows only where all its entries fit the height it's given, whole and at the person's text size; where they
/// don't, as at the largest sizes, it takes no room, and the headings, the search and VoiceOver's rotor reach the
/// groups. Internal: ``OptionSearchList`` shows it, through the list it shares with ``PeoplePicker``.
struct SectionIndex: View {
    private let entries: [SectionIndexEntry]
    private let current: Int
    private let jump: (Int) -> Void

    /// An index of `entries`, at least one, at the entry `current`, as the list says, which runs `jump` with the place
    /// in it of each entry jumped to.
    init(_ entries: [SectionIndexEntry], current: Int, jump: @escaping (Int) -> Void) {
        self.entries = entries
        self.current = current
        self.jump = jump
    }

    @Environment(\.resolvedTheme) private var theme
    /// The strip's height, which a touch's place along it is measured against.
    @State private var height: CGFloat = 0
    /// The entry under the finger, while one is down: a drag jumps again only on a new one.
    @State private var touched: Int?
    /// The jumps to another entry than the one the list was at, which the selection haptic follows: a person's
    /// scrolling moves the entry without one.
    @State private var jumps = 0

    var body: some View {
        ViewThatFits(in: .vertical) {
            strip
            // Too tall for the room: no index, and no room taken.
            Color.clear.frame(width: 0, height: 0)
        }
        .frame(maxHeight: .infinity)
    }

    /// The entries, top to bottom, taking touches along their whole height.
    private var strip: some View {
        let shown = shownEntry
        return VStack(spacing: 0) {
            ForEach(entries) { entry in
                entry.title
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .textLook(.markLabel)
        .foregroundStyle(SectionIndexLook.color(in: theme))
        .padding(.horizontal, theme.spacing.xxSmall)
        .minimumHitArea()
        .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    touch(SectionIndexLook.position(atY: drag.location.y, height: height, count: entries.count))
                }
                .onEnded { _ in
                    touched = nil
                }
        )
        .viewAccessibility(SectionIndexLook.accessibility(title: entries[shown].title)) { (direction: StepDirection) in
            go(to: PositionInput.stepped(shown, direction, in: 0...(entries.count - 1)))
        }
        .haptic(.selection, trigger: jumps)
    }

    /// The entry the list is at, kept within the entries.
    private var shownEntry: Int {
        min(max(current, 0), entries.count - 1)
    }

    /// A finger down or moving over the entry at `position`: jumps there, once for each entry it comes to.
    private func touch(_ position: Int) {
        guard position != touched else { return }
        touched = position
        go(to: position)
    }

    /// Jumps to the entry at `position`, counting a jump for the haptic where it's another than the one the list is at.
    private func go(to position: Int) {
        if position != shownEntry {
            jumps += 1
        }
        jump(position)
    }
}

/// What an index shows, what a touch on it lands on, and what VoiceOver hears of it: pure value code, which writes
/// nothing to the log; the list around it writes each jump.
enum SectionIndexLook {
    /// "Index": VoiceOver's name for a list's index.
    static var label: LocalizedStringResource {
        LocalizedStringResource(
            "Index",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the column of short words, such as the letters A to Z, at the edge of a long list \
                of options: a person swipes up or down on it to jump from one part of the list to the next.
                """
        )
    }

    /// What VoiceOver hears of an index at the entry `title`: one adjustable element, "Index", with the entry as its
    /// value; a swipe up jumps to the next entry, a swipe down to the one before.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(label)),
            value: .given(title),
            adjustment: ViewAccessibility.Adjustment(
                increment: StepDirection.increment,
                decrement: StepDirection.decrement
            ),
            inputLabels: [.kit(label)]
        )
    }

    /// The entries' colour: the accent's text colour, as a text button's words, since each entry acts.
    static func color(in theme: ResolvedTheme) -> Color {
        ButtonColors.colors(.borderless, tone: .accent, isEnabled: true, in: theme.palette).label
    }

    /// The entry, from 0, under a touch `offset` points down an index `height` points tall of `count` entries of
    /// equal height. A touch above or below it takes the entry at that end; an index with no height gives the first.
    static func position(atY offset: CGFloat, height: CGFloat, count: Int) -> Int {
        guard count > 0, height > 0, offset.isFinite else { return 0 }
        let index = Int((offset / height * CGFloat(count)).rounded(.down))
        return min(max(index, 0), count - 1)
    }
}
