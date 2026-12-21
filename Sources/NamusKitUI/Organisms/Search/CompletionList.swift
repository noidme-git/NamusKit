import NamusKitCore
import SwiftUI

extension View {
    /// Floats a list of completions by this field while people type, such as the people an @mention can name, the
    /// commands after a slash, or addresses that start with what was typed, and hands the app the one chosen.
    ///
    /// The app passes the items it found for what was typed, a few at most, such as the best five, and draws each
    /// row's content, such as a ``ListRow`` with an ``Avatar`` for a person: the list makes each row a button, so give
    /// it what a row shows, not a control of its own. It floats under the field, or over it with `edge: .top`, as a
    /// composer at the foot of a screen needs, as wide as the field, on the theme's menu surface. Choosing a row hands
    /// the app its item and closes the list. With a keyboard, the arrow keys move a highlight from row to row and
    /// Return chooses the highlighted one; with none highlighted, Return goes on to the field. Escape closes it.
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
    /// Views laid out after the field draw over what floats past its edge: give the field's place a higher
    /// `zIndex(_:)` where they would.
    ///
    /// - States: hidden, or showing some rows; none, while there are no items; a row highlighted from the keyboard.
    /// - Interactions: a tap on a row; the arrow keys, Return and Escape.
    ///
    /// VoiceOver hears how many rows show as the list appears and as that changes, "3 suggestions", and reads the list
    /// after the field, each row a button; escape closes it. The rows wrap and grow with Dynamic Type, and the list
    /// mirrors in right-to-left languages.
    ///
    /// It writes to the log under "ui.completion-list": at debug how many rows show, as it shows and as that changes;
    /// at info each choice, with the row's place and whether a tap or the keyboard chose it. Never the rows' words.
    ///
    /// Don't use it for a search's results: they're a screen's list. Don't use it for a choice among fixed options:
    /// that's a `Menu` or a ``ChoiceGroup``.
    ///
    /// - Made of: the app's rows, each in a button with the theme's focus ring, the highlighted one on a selected
    ///   surface, in a stack on the theme's menu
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
                    .padding(edge == .top ? .bottom : .top, theme.spacing.xSmall)
                    // A frame with no height at the field's edge, which the list hangs from, past the edge.
                    .frame(height: 0, alignment: edge == .top ? .bottom : .top)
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

/// The rows, each a button, on the theme's menu surface: the highlighted one, where the keyboard moved, on a selected
/// surface. It writes how many rows show and announces it.
struct CompletionListPanel<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let highlighted: Int?
    let choose: (Item, Int) -> Void
    @ViewBuilder let row: (Item) -> Row

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer

    var body: some View {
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
            }
        }
        .fixedSize(horizontal: false, vertical: true)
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
}
