import NamusSyntax

/// What each built-in effect of 8.11.2 takes, whether it finishes later, and its result. The effects, and how each is
/// spelled, are NamusSyntax's ``BuiltInEffect``, which the parser reads too, so the two can never differ.
extension BuiltInEffect {
    /// What an effect takes as its arguments.
    enum Arguments: Hashable, Sendable {
        /// None.
        case none
        /// A state of the declaration.
        case state
        /// A screen call; `present` takes a `style` too.
        case screenCall
        /// A tab, as an implicit member.
        case tab
        /// An alert of the screen.
        case alert
        /// A string literal: a theme id in the manifest's `themeChoices`.
        case themeID
        /// A source of the screen.
        case source
        /// A link, as an implicit member, and its parameters.
        case link
        /// A `string`, or a link and its parameters, labelled.
        case share
        /// A constant case of `Permission` (8.5.1).
        case permission
    }

    /// What the effect takes.
    var arguments: Arguments {
        switch self {
        case .stateReset: .state
        case .navigatePush, .navigatePresent: .screenCall
        case .navigateBack, .navigateDismiss: .none
        case .navigateTab: .tab
        case .alertShow: .alert
        case .themeChoose: .themeID
        case .dataReload, .dataLoadMore: .source
        case .linkOpen: .link
        case .shareShow: .share
        case .permissionRequest: .permission
        }
    }

    /// Whether the effect finishes later, written `await`.
    var finishesLater: Bool {
        switch self {
        case .dataReload, .dataLoadMore, .linkOpen, .shareShow, .permissionRequest: true
        case .stateReset, .navigatePush, .navigatePresent, .navigateBack, .navigateDismiss, .navigateTab, .alertShow,
             .themeChoose: false
        }
    }

    /// The effect's result, when it has one: `permission.request` gives whether the person allowed it.
    var result: StaticType? {
        self == .permissionRequest ? .bool : nil
    }
}
