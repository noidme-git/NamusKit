/// The type of a value, or of a place that takes one, as the check knows it (spec 8.5.1).
///
/// The built-in types of the 0.1 format, with `text` and `loadable<T>`, which only the language uses. A record or an
/// enumeration of the project or of the vocabulary is named by its TypeName, since the two share one set of names
/// (8.3). The built-in records and enumerations of 8.5.1 are told apart from them: their names are in no scope, so a
/// project may declare a type with the same name.
public indirect enum StaticType: Hashable, Sendable {
    /// `bool`.
    case bool
    /// `integer`.
    case integer
    /// `number`.
    case number
    /// `decimal`.
    case decimal
    /// `string`.
    case string
    /// `id`.
    case id
    /// `date`.
    case date
    /// `duration`.
    case duration
    /// `money`.
    case money
    /// `image`.
    case image
    /// Words for a person to read: only the type of a property of the vocabulary or of a table of chapter 8.
    case text
    /// `list<T>`.
    case list(StaticType)
    /// `T?`: a `T`, or nothing.
    case optional(StaticType)
    /// `loadable<T>`: the phase of a source, and its value once loaded.
    case loadable(StaticType)
    /// A record of the project or of the vocabulary, by its TypeName.
    case record(String)
    /// An enumeration of the project or of the vocabulary, by its TypeName.
    case enumeration(String)
    /// A record the language declares for the values of a few properties (8.5.1).
    case builtInRecord(BuiltInRecord)
    /// An enumeration the language declares (8.5.1).
    case builtInEnumeration(BuiltInEnumeration)
    /// The entries of one word of the manifest, each a case: its tabs, its backends or its links (8.5.1).
    case entries(EntryWord)
    /// The error a `catch` names, with its `kind` (8.11.3).
    case error

    /// The type without `?`.
    public var unwrapped: StaticType {
        if case .optional(let wrapped) = self { return wrapped }
        return self
    }

    /// Whether the type is a list.
    public var isList: Bool {
        if case .list = self { true } else { false }
    }

    /// Whether the type is `T?`.
    public var isOptional: Bool {
        if case .optional = self { return true }
        return false
    }
}

/// A record the language declares for the values of a few properties (spec 8.5.1).
public enum BuiltInRecord: String, CaseIterable, Hashable, Sendable {
    /// An endpoint's `cache`.
    case cache = "Cache"
    /// A screen's `search`.
    case search = "Search"
    /// A view statement of a `toolbar` region.
    case toolbarItem = "ToolbarItem"
    /// A backend's `writeBudget`.
    case writeBudget = "WriteBudget"
}

/// An enumeration the language declares (spec 8.5.1). Like every built-in enumeration it is open (G8).
public enum BuiltInEnumeration: String, CaseIterable, Hashable, Sendable {
    /// An alert's `style`.
    case alertStyle = "AlertStyle"
    /// An alert button's `role`.
    case buttonRole = "ButtonRole"
    /// `Cache`'s `storage`.
    case cacheStorage = "CacheStorage"
    /// The error kinds a runtime gives a failed effect or source.
    case errorKind = "ErrorKind"
    /// The `alignment` of the `frame` modifier.
    case frameAlignment = "FrameAlignment"
    /// A link's `opens`.
    case linkDestination = "LinkDestination"
    /// A link's `params`.
    case linkParameter = "LinkParameter"
    /// An endpoint's `method`.
    case method = "Method"
    /// The `edges` of the `padding` modifier.
    case paddingEdge = "PaddingEdge"
    /// The permission `permission.request` asks for; a vocabulary may add permissions.
    case permission = "Permission"
    /// `navigate.present`'s `style`.
    case presentStyle = "PresentStyle"
    /// A backend's `route`.
    case route = "Route"
    /// The `legibilityScrim` modifier.
    case scrimEdge = "ScrimEdge"
    /// The `width` and `height` of the `frame` modifier.
    case sizing = "Sizing"
    /// The spacings of the theme.
    case spacing = "Spacing"
    /// The `surface` modifier; a vocabulary may add roles.
    case surfaceRole = "SurfaceRole"
    /// A tab's `role`.
    case tabRole = "TabRole"
    /// A screen's `titleDisplay`.
    case titleDisplay = "TitleDisplay"
    /// `ToolbarItem`'s `placement`.
    case toolbarPlacement = "ToolbarPlacement"

    /// The enumeration's own cases, in the order 8.5.1 lists them; ``Vocabulary/cases(of:)`` adds those a
    /// vocabulary adds.
    public var cases: [String] {
        switch self {
        case .alertStyle: ["alert", "confirmationDialog"]
        case .buttonRole: ["cancel", "destructive"]
        case .cacheStorage: ["memory", "disk"]
        case .errorKind: ["refused", "cancelled", "failed", "offline", "permissionDenied"]
        case .frameAlignment: ["leading", "center", "trailing", "top", "bottom"]
        case .linkDestination: ["inApp", "browser"]
        case .linkParameter: ["id", "string"]
        case .method: ["get", "post", "put", "patch", "delete"]
        case .paddingEdge: ["top", "bottom", "leading", "trailing", "horizontal", "vertical"]
        case .permission: ["notifications", "location", "camera", "microphone", "contacts", "bluetooth"]
        case .presentStyle: ["sheet", "fullScreen"]
        case .route: ["direct", "private", "switchable"]
        case .scrimEdge: ["top", "bottom"]
        case .sizing: ["fill", "fit"]
        case .spacing: ["xxSmall", "xSmall", "small", "medium", "large", "xLarge", "xxLarge", "xxxLarge"]
        case .surfaceRole:
            ["background", "card", "field", "chip", "bar", "floatingControl", "sheet", "menu", "overlayOnMedia"]
        case .tabRole: ["search"]
        case .titleDisplay: ["inline", "large"]
        case .toolbarPlacement:
            ["primaryAction", "secondaryAction", "cancellationAction", "confirmationAction", "principal"]
        }
    }
}

/// A word of the manifest's entries whose entries form an enumeration (spec 8.5.1): `.home` names a tab where a tab
/// is expected.
public enum EntryWord: String, CaseIterable, Hashable, Sendable {
    /// `tab` entries.
    case tab
    /// `backend` entries.
    case backend
    /// `link` entries.
    case link
}
