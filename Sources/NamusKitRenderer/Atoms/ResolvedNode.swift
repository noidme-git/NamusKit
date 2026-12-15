import NamusKitLanguage
import SwiftUI

/// A node as its adapter draws it: its component, its resolved properties, and what it holds and does.
///
/// The renderer makes one each time a node's values change, and hands it to the node's ``ComponentAdapter``. An
/// adapter reads ``properties``, draws ``slot(_:)`` and ``children()`` where its component places them, and calls
/// ``perform(_:)`` when the component's event happens:
///
/// ```swift
/// ComponentAdapter(schema) { node in
///     VideoTile(title: node.properties.text("title") ?? "") {
///         node.perform("tap")
///     }
/// }
/// ```
///
/// The node's modifiers and what VoiceOver reads (`a11y`) are applied around what the adapter draws: an adapter never
/// applies them itself, so every component takes them the same way.
public struct ResolvedNode: Sendable {
    /// The component the node creates.
    public let type: ComponentType
    /// The node's properties.
    public let properties: ResolvedProperties
    /// Where the node is in its screen, as a JSON Pointer into its file.
    package let path: JSONPointer
    /// The node as the definition holds it.
    package let node: Node
    /// The names a `ForEach` or a fragment brings into scope here.
    package let locals: LocalScope
    /// Draws what the node holds and runs its events.
    let actions: NodeActions

    /// Runs the action list the node holds for `event`, if its component declares the event and the node holds a list
    /// for it. Does nothing otherwise.
    @MainActor
    public func perform(_ event: Identifier) {
        actions.perform(event)
    }

    /// What the node holds in its slot `name`, drawn by the renderer; nil when the node fills no such slot.
    @MainActor
    public func slot(_ name: Identifier) -> AnyView? {
        actions.slot(name)
    }

    /// The node's children, drawn in order by the renderer, `ForEach` rows included.
    @MainActor
    public func children() -> AnyView {
        actions.children()
    }

    /// Runs the named action VoiceOver offers at `index` in the node's `a11y` actions: a person's action.
    ///
    /// - Returns: The task running its list; nil when the node offers no action at `index`, or the list was dropped.
    @MainActor
    @discardableResult
    func performAccessibilityAction(at index: Int) -> Task<Void, Never>? {
        actions.accessibilityAction(index)
    }

    /// Whether the node holds an action list for `event`.
    func handles(_ event: Identifier) -> Bool {
        node.events[event] != nil
    }

    /// Whether the node fills its slot `name`.
    public func hasSlot(_ name: Identifier) -> Bool {
        node.slots[name] != nil
    }
}

/// What a node's adapter can ask the renderer to do: run an event, draw a slot, draw the children.
struct NodeActions: Sendable {
    let perform: @MainActor @Sendable (Identifier) -> Void
    let slot: @MainActor @Sendable (Identifier) -> AnyView?
    let children: @MainActor @Sendable () -> AnyView
    let accessibilityAction: @MainActor @Sendable (Int) -> Task<Void, Never>?
}

/// The names a `ForEach` or a fragment brings into scope for the nodes inside it.
package struct LocalScope: Hashable, Sendable {
    /// The current element of each enclosing `ForEach`, by the name its `as` gives.
    var elements: [Identifier: Value] = [:]
    /// The index of the innermost `ForEach`'s current element.
    var index: Int?
    /// The parameters of the fragment the node is in; nil in a screen's own tree, which reads the screen's.
    var fragmentParameters: [Identifier: Value]?
    /// The names in scope whose values are sensitive: the element and `index` of each list that's sensitive, as the
    /// innermost list binding the name made them, and the fragment parameters given a sensitive value.
    var sensitiveNames: Set<String> = []
    /// What tells the rows of each enclosing `ForEach` apart, outermost first, so a row's events run apart from its
    /// siblings'. Held in memory only, never logged: keys come from content.
    var rowKeys: [String] = []

    /// No names: a screen's own tree.
    package init() {}
}
