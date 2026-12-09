/// One node of a screen's tree: a component, what it's given, and what it holds.
///
/// A node's ``type`` is the Swift type it creates. Its parts sit in separate objects, so no key means two things:
/// ``properties`` (`props`) are the component's initialiser arguments, ``slots`` its view-builder arguments by label,
/// ``children`` a container's content, ``events`` (`on`) the action lists its events run, ``modifiers`` how it's
/// placed and shown, and ``accessibility`` (`a11y`) what VoiceOver reads.
public struct Node: Hashable, Sendable {
    /// The component the node creates.
    public let type: ComponentType
    /// The node's identifier, unique in its screen; nil when it has none.
    public let id: Identifier?
    /// The node is drawn only while this formula is true (`if`); nil when it's always drawn. A formula that has no
    /// value counts as false.
    public let condition: Formula?
    /// The component's properties by name (`props`).
    public let properties: [Identifier: PropertyValue]
    /// How the node is placed and shown.
    public let modifiers: Modifiers
    /// What VoiceOver reads (`a11y`).
    public let accessibility: Accessibility
    /// The action lists the component's events run, by event (`on`).
    public let events: [Identifier: [Action]]
    /// A container's content, in order.
    public let children: [Node]
    /// The component's slots by label, such as a row's `leading` and `trailing`.
    public let slots: [Identifier: Node]
    /// What's drawn when a required property has no value; nil for the renderer's neutral placeholder. Kept in a list
    /// so a node can hold a node.
    private let fallbackStorage: [Node]

    /// What's drawn when a required property has no value; nil for the renderer's neutral placeholder.
    public var fallback: Node? { fallbackStorage.first }

    /// A node read from a definition.
    init(
        type: ComponentType,
        id: Identifier? = nil,
        condition: Formula? = nil,
        properties: [Identifier: PropertyValue] = [:],
        modifiers: Modifiers = Modifiers(),
        accessibility: Accessibility = Accessibility(),
        events: [Identifier: [Action]] = [:],
        children: [Node] = [],
        slots: [Identifier: Node] = [:],
        fallback: Node? = nil
    ) {
        self.type = type
        self.id = id
        self.condition = condition
        self.properties = properties
        self.modifiers = modifiers
        self.accessibility = accessibility
        self.events = events
        self.children = children
        self.slots = slots
        fallbackStorage = fallback.map { [$0] } ?? []
    }

    /// The nodes the node holds directly: its children, its slots (by label) and its fallback.
    var containedNodes: [(key: String, index: Int?, node: Node)] {
        children.enumerated().map { ("children", $0.offset, $0.element) }
            + slots.sorted { $0.key < $1.key }.map { ("slots/" + $0.key.rawValue, nil, $0.value) }
            + fallbackStorage.map { ("fallback", nil, $0) }
    }
}

extension Node {
    /// How a node is placed and shown. Every value comes from the theme: spacing by name, surfaces by role, frames
    /// that fill or fit. There's no point size, colour, font or radius.
    public struct Modifiers: Hashable, Sendable {
        /// The theme's spacing, by name.
        public enum Spacing: String, Hashable, Sendable, CaseIterable {
            /// The smallest spacing.
            case xxSmall
            /// Very small spacing.
            case xSmall
            /// Small spacing.
            case small
            /// The default spacing.
            case medium
            /// Large spacing.
            case large
            /// Very large spacing.
            case xLarge
            /// Larger spacing.
            case xxLarge
            /// The largest spacing.
            case xxxLarge
        }

        /// An edge padding applies to. Leading and trailing follow the reading direction.
        public enum Edge: String, Hashable, Sendable, CaseIterable {
            /// The top edge.
            case top
            /// The bottom edge.
            case bottom
            /// The edge where reading starts.
            case leading
            /// The edge where reading ends.
            case trailing
            /// Leading and trailing.
            case horizontal
            /// Top and bottom.
            case vertical
        }

        /// Padding on every edge, or on some.
        public enum Padding: Hashable, Sendable {
            /// The same spacing on every edge.
            case all(Spacing)
            /// Spacing on the given edges.
            case edges(Set<Edge>, Spacing)
        }

        /// How a frame sizes along one axis.
        public enum Sizing: String, Hashable, Sendable, CaseIterable {
            /// As large as the space offered.
            case fill
            /// As large as the content.
            case fit
        }

        /// Where content sits in a larger frame.
        public enum Alignment: String, Hashable, Sendable, CaseIterable {
            /// At the leading edge.
            case leading
            /// In the middle.
            case center
            /// At the trailing edge.
            case trailing
            /// At the top.
            case top
            /// At the bottom.
            case bottom
        }

        /// How a node fills the space it's offered.
        public struct Frame: Hashable, Sendable {
            /// How the width sizes; nil to leave it to the component.
            public let width: Sizing?
            /// How the height sizes; nil to leave it to the component.
            public let height: Sizing?
            /// Where the content sits; nil for the centre.
            public let alignment: Alignment?
        }

        /// The edge a legibility scrim darkens behind text over media.
        public enum ScrimEdge: String, Hashable, Sendable, CaseIterable {
            /// The top edge.
            case top
            /// The bottom edge.
            case bottom
        }

        /// The theme's surface roles a node may ask for.
        static let surfaceRoles = [
            "background", "card", "field", "chip", "bar", "floatingControl", "sheet", "menu", "overlayOnMedia",
            "outgoingBubble", "incomingBubble"
        ]

        /// Padding around the node.
        public var padding: Padding?
        /// The surface role the node is drawn on: a literal role name, or a formula choosing one.
        public var surface: PropertyValue?
        /// How the node fills its space.
        public var frame: Frame?
        /// Whether the node is disabled: a literal or a formula. A disabled node keeps its identity.
        public var disabled: PropertyValue?
        /// Whether the node's content is concealed, as sensitive media is: a literal or a formula.
        public var concealed: PropertyValue?
        /// Whether the node is drawn as a loading skeleton: a literal or a formula.
        public var skeleton: PropertyValue?
        /// Whether the node is redacted in the app switcher's snapshot and in widgets.
        public var privacySensitive: Bool?
        /// The edge a legibility scrim darkens.
        public var legibilityScrim: ScrimEdge?
        /// Per-component token overrides for this part of the tree, by component and token.
        public var componentTokens: [Identifier: [Identifier: Literal]]

        /// No modifiers.
        public init() {
            componentTokens = [:]
        }
    }

    /// What VoiceOver reads for a node, beyond what its component gives.
    public struct Accessibility: Hashable, Sendable {
        /// A named action VoiceOver offers, as a component's swipe or hold actions are offered.
        public struct CustomAction: Hashable, Sendable {
            /// The action's name: words, untranslated words, or a formula.
            public let name: PropertyValue
            /// The actions it runs.
            public let actions: [Action]
        }

        /// The label: words, untranslated words, or a formula.
        public var label: PropertyValue?
        /// The hint.
        public var hint: PropertyValue?
        /// The value read after the label.
        public var value: PropertyValue?
        /// Whether VoiceOver skips the node.
        public var isHidden = false
        /// Whether the node is a header VoiceOver can jump to.
        public var isHeader = false
        /// Whether the node and its content are read as one element.
        public var combinesChildren = false
        /// The order VoiceOver reads the node in among its siblings, from -100 to 100.
        public var sortPriority: Int?
        /// Named actions VoiceOver offers.
        public var actions: [CustomAction] = []

        /// Nothing beyond what the component gives.
        public init() {}
    }
}
