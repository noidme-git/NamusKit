import NamusKitCore
import SwiftUI

extension View {
    /// Floats a list of completions by this field while people type, such as the people an @mention can name, the
    /// commands after a slash, or addresses that start with what was typed, and hands the app the one chosen.
    ///
    /// The app passes the items it found for what was typed, best first, and draws each row's content, such as a
    /// ``ListRow`` with an ``Avatar`` for a person: the list makes each row a button, so give it what a row shows, not
    /// a control of its own. It floats under the field, or over it with `edge: .top`, as a composer at the foot of a
    /// screen needs, as wide as the field, on the theme's menu surface. It reaches at most the height its
    /// ``CompletionListTokens`` give, 240 points unless they say otherwise, and its rows scroll past that; where the
    /// field has less room past it, such as a composer over the keyboard on a phone turned on its side, give a lower
    /// height with `componentTokens(_:_:)`. Choosing a row hands the app its item and closes the list.
    ///
    /// The list answers the keys that reach the field while it shows: the up and down arrows move a highlight from row
    /// to row, scrolling it into view, Return chooses the highlighted row, or goes on to the field where none is, and
    /// Escape closes the list. A text field may keep some of those keys for itself, as one of several lines keeps the
    /// arrows for moving between its lines and Return for a new one, and the list never sees them there.
    ///
    /// ```swift
    /// Composer(text: $draft) { send() }
    ///     .completionList(isPresented: $isMentioning, items: mentions, edge: .top) { person in
    ///         draft.complete(mention: person)
    ///     } row: { person in
    ///         ListRow(person.name) { Avatar(person.name, image: person.photo, size: .small) }
    ///     }
    /// ```
    ///
    /// It floats over what's laid out around the field: give the field's place a higher `zIndex(_:)` where views laid
    /// out after it would draw over the list. In a `List` or a `Form`, each row is drawn on its own, so the rows after
    /// the field draw over the list whatever its `zIndex(_:)`, and in a `ScrollView` the list is cut off at the
    /// scroll's edge: there, show the completions as rows of the form under the field instead.
    ///
    /// - States: hidden, or showing some rows; none, while there are no items; a row highlighted from the keyboard;
    ///   more rows than fit its height, which scroll.
    /// - Interactions: a tap on a row; a scroll through its rows; the arrow keys, Return and Escape.
    ///
    /// VoiceOver hears how many rows show as the list appears and as that changes, "3 suggestions", and reads the list
    /// after the field, each row a button, the highlighted one selected; escape closes it. The rows wrap and grow with
    /// Dynamic Type, and the list mirrors in right-to-left languages.
    ///
    /// It writes to the log under "ui.completion-list": at debug how many rows show, as it shows and as that changes;
    /// at info each choice, with the row's place and whether a tap or the keyboard chose it. Never the rows' words.
    ///
    /// Don't use it for a search's results: they're a screen's list. Don't use it for a choice among fixed options:
    /// that's a `Menu` or a ``ChoiceGroup``.
    ///
    /// - Made of: the app's rows, each in a button with the theme's focus ring, the highlighted one on a selected
    ///   surface, in a stack that scrolls past its tokens' height, on the theme's menu
    ///   `surface(_:isSelected:isFocused:isInvalid:isInteractive:extendingInto:)`.
    /// - Used by: an app's mentions, commands and address suggestions.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the list shows: the app's to set as people type, and the list's to clear once a row is
    ///     chosen or it's escaped.
    ///   - items: The completions for what was typed, best first.
    ///   - edge: The field's edge the list floats past: under it, the default, or over it.
    ///   - onChoose: What choosing a row does, with its item, such as completing the words in the field.
    ///   - row: What a row shows of its item.
    public func completionList<Item: Identifiable, Row: View>(
        isPresented: Binding<Bool>,
        items: [Item],
        edge: VerticalEdge = .bottom,
        onChoose: @escaping (Item) -> Void,
        @ViewBuilder row: @escaping (Item) -> Row
    ) -> some View {
        modifier(CompletionListModifier(
            isPresented: isPresented,
            items: items,
            edge: edge,
            onChoose: onChoose,
            row: row
        ))
    }
}

/// The field, its keys, and the list floating past its edge while it shows.
private struct CompletionListModifier<Item: Identifiable, Row: View>: ViewModifier {
    let isPresented: Binding<Bool>
    let items: [Item]
    let edge: VerticalEdge
    let onChoose: (Item) -> Void
    let row: (Item) -> Row

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var highlighted: Int?

    func body(content: Content) -> some View {
        let events = CompletionListEvents(log: log)
        let isShowing = isPresented.wrappedValue && !items.isEmpty
        let alignment: Alignment = edge == .top ? .top : .bottom
        // The list hangs from the field's edge, past it: up from its top edge, or down from its bottom one.
        let hanging: Alignment = edge == .top ? .bottom : .top
        content
            .overlay(alignment: alignment) {
                if isShowing {
                    CompletionListPanel(items: items, highlighted: highlighted) { item, index in
                        CompletionListLook.choose(
                            item,
                            at: index,
                            source: .tap,
                            isPresented: isPresented,
                            events: events,
                            onChoose: onChoose
                        )
                    } row: { item in
                        row(item)
                    }
                    .viewAccessibility(CompletionListLook.accessibility) { (_: CompletionListLook.Close) in
                        isPresented.wrappedValue = false
                    }
                    // The room it may take past the field: as much as its rows need, up to the most, past which they
                    // scroll.
                    .frame(height: CompletionListLook.maximumHeight(in: theme), alignment: hanging)
                    .padding(edge == .top ? .bottom : .top, theme.spacing.xSmall)
                    // A frame with no height at the field's edge, which the list hangs from, past the edge.
                    .frame(height: 0, alignment: hanging)
                    .motionTransition(.opacity)
                }
            }
            .onKeyPress(keys: CompletionListLook.keys) { press in
                isShowing ? keyPressed(press.key, events: events) : .ignored
            }
            .onChange(of: isShowing) {
                highlighted = nil
            }
            .onChange(of: items.map(\.id)) {
                highlighted = nil
            }
    }
}

extension CompletionListModifier {
    /// What `key` does while the list shows: an arrow moves the highlight, Escape closes the list, and Return chooses
    /// the highlighted row, or goes on to the field where none is.
    private func keyPressed(_ key: KeyEquivalent, events: CompletionListEvents) -> KeyPress.Result {
        switch key {
        case .downArrow, .upArrow:
            let move: CompletionListLook.Move = key == .downArrow ? .down : .up
            highlighted = CompletionListLook.highlight(after: highlighted, moving: move, count: items.count)
            return .handled
        case .escape:
            isPresented.wrappedValue = false
            return .handled
        default:
            let handled = CompletionListLook.returnPressed(
                highlighted: highlighted,
                items: items,
                isPresented: isPresented,
                events: events,
                onChoose: onChoose
            )
            return handled ? .handled : .ignored
        }
    }
}

/// The rows, each a button, on the theme's menu surface: as tall as they are where they fit the room it's given, and
/// that room otherwise, where they scroll, the highlighted one kept in view. The highlighted row, where the keyboard
/// moved, is on a selected surface and read as selected. It writes how many rows show and announces it.
struct CompletionListPanel<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let highlighted: Int?
    let choose: (Item, Int) -> Void
    @ViewBuilder let row: (Item) -> Row

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer

    var body: some View {
        // Measured by height only, so the rows keep the field's width.
        ViewThatFits(in: .vertical) {
            rows
                .fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { scroll in
                ScrollView {
                    rows
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: highlighted, initial: true) {
                    // Scrolled the least way that shows the whole row, as the arrow keys move the highlight.
                    if let highlighted, items.indices.contains(highlighted) {
                        scroll.scrollTo(items[highlighted].id)
                    }
                }
            }
        }
        .clipShape(theme.corners.shape(for: .menu))
        .surface(.menu)
        .logsShowing(items.count, as: CompletionListEvents.self)
        .onAppear {
            CompletionListLook.announce(from: 0, to: items.count, locale: locale, announcer: announcer)
        }
        .onChange(of: items.count) { old, new in
            CompletionListLook.announce(from: old, to: new, locale: locale, announcer: announcer)
        }
    }

    /// The rows, one under another.
    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Button {
                    choose(item, index)
                } label: {
                    row(item)
                        .padding(.horizontal, theme.spacing.medium)
                        .padding(.vertical, theme.spacing.small)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                        .background {
                            if index == highlighted {
                                Color.clear.surface(CompletionListLook.highlight, in: Rectangle())
                            }
                        }
                }
                .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.rectangle))
                .viewAccessibility(CompletionListLook.rowAccessibility(isHighlighted: index == highlighted))
            }
        }
    }
}
