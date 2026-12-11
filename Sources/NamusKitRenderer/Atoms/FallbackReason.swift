import NamusKitLanguage

/// Why the renderer drew a node's fallback, or its own neutral placeholder, instead of the node.
///
/// Every reason fails closed: the person sees the node's `fallback`, or a quiet "Couldn't show this", never raw error
/// text, a value or a stack trace. The log writes the reason's ``kind`` and the node's place in its screen, never a
/// value or a word.
public enum FallbackReason: Hashable, Sendable {
    /// No adapter draws the node's component: a kit registered its schema, but nothing in this app draws it.
    case noAdapter
    /// A required property has no value: its formula is unavailable at run time, its words couldn't be placed, or
    /// its value doesn't fit the component, such as money in a currency that isn't one.
    case propertyUnavailable(Identifier)
    /// Navigation reached a screen the app draws in Swift, and the app supplied no view for it.
    case nativeScreenUnavailable
    /// Navigation reached a screen the app doesn't hold.
    case screenUnavailable

    /// The reason's name, as the log writes it.
    public var kind: String {
        switch self {
        case .noAdapter: "noAdapter"
        case .propertyUnavailable: "propertyUnavailable"
        case .nativeScreenUnavailable: "nativeScreenUnavailable"
        case .screenUnavailable: "screenUnavailable"
        }
    }
}
