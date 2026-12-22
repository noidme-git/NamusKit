/// What a surface is for. Views ask the theme for a role's surface, never for a material, so one theme can draw a card
/// as a solid panel and another as an outline, and every view follows.
///
/// The roles fall into Apple's two layers. Content sits on ``background``, ``card``, ``field``, ``chip``,
/// ``outgoingBubble`` and ``incomingBubble``. The others float above it, the only layer Liquid Glass belongs on:
/// ``bar``, ``floatingControl``, ``sheet``, ``menu`` and ``overlayOnMedia``.
///
/// ```swift
/// VStack { ... }
///     .padding()
///     .surface(.card)
/// ```
public enum SurfaceRole: Sendable, Hashable, CaseIterable {
    /// Behind a whole screen.
    case background
    /// A panel of content: a card, a grouped section, a banner.
    case card
    /// A text field, or another input people type into.
    case field
    /// A small control or tag: a chip, a filter, a segment.
    case chip
    /// A bar of controls along an edge that the kit or the app draws: an action bar, a filter bar, a composer. The
    /// system's tab bar and toolbars keep their own Liquid Glass, tinted by the theme.
    case bar
    /// A control that floats over content: a floating button, a toast.
    case floatingControl
    /// A sheet or a panel presented over the screen.
    case sheet
    /// A menu or a popover.
    case menu
    /// A control or a label over photos and video.
    case overlayOnMedia
    /// A bubble holding something the person using the app sent, such as a message: opaque in every built-in family,
    /// in the accent's quiet colour where the family fills it, so a run of them reads apart from the other side's.
    case outgoingBubble
    /// A bubble holding something another person sent: opaque in every built-in family, as a card is.
    case incomingBubble

    /// Whether the role floats over content, in Apple's functional layer, rather than being part of it. A floating
    /// surface coloured in a tone takes the tone's fill, as a prominent action does; a content surface takes the
    /// tone's quiet surface.
    var isFloating: Bool {
        switch self {
        case .background, .card, .field, .chip, .outgoingBubble, .incomingBubble: false
        case .bar, .floatingControl, .sheet, .menu, .overlayOnMedia: true
        }
    }

    /// Whether people act on the surface itself, so its edge must stand out: fields, chips and floating controls.
    var isInteractive: Bool {
        switch self {
        case .field, .chip, .floatingControl: true
        case .background, .card, .bar, .sheet, .menu, .overlayOnMedia, .outgoingBubble, .incomingBubble: false
        }
    }
}

/// One value for each surface role.
struct RoleValues<Value> {
    private var background: Value
    private var card: Value
    private var field: Value
    private var chip: Value
    private var bar: Value
    private var floatingControl: Value
    private var sheet: Value
    private var menu: Value
    private var overlayOnMedia: Value
    private var outgoingBubble: Value
    private var incomingBubble: Value

    /// Makes the value for each role.
    init(_ make: (SurfaceRole) -> Value) {
        background = make(.background)
        card = make(.card)
        field = make(.field)
        chip = make(.chip)
        bar = make(.bar)
        floatingControl = make(.floatingControl)
        sheet = make(.sheet)
        menu = make(.menu)
        overlayOnMedia = make(.overlayOnMedia)
        outgoingBubble = make(.outgoingBubble)
        incomingBubble = make(.incomingBubble)
    }

    /// The value for `role`.
    subscript(role: SurfaceRole) -> Value {
        get {
            switch role {
            case .background: background
            case .card: card
            case .field: field
            case .chip: chip
            case .bar: bar
            case .floatingControl: floatingControl
            case .sheet: sheet
            case .menu: menu
            case .overlayOnMedia: overlayOnMedia
            case .outgoingBubble: outgoingBubble
            case .incomingBubble: incomingBubble
            }
        }
        set {
            switch role {
            case .background: background = newValue
            case .card: card = newValue
            case .field: field = newValue
            case .chip: chip = newValue
            case .bar: bar = newValue
            case .floatingControl: floatingControl = newValue
            case .sheet: sheet = newValue
            case .menu: menu = newValue
            case .overlayOnMedia: overlayOnMedia = newValue
            case .outgoingBubble: outgoingBubble = newValue
            case .incomingBubble: incomingBubble = newValue
            }
        }
    }
}

extension RoleValues: Sendable where Value: Sendable {}
extension RoleValues: Equatable where Value: Equatable {}
extension RoleValues: Hashable where Value: Hashable {}
