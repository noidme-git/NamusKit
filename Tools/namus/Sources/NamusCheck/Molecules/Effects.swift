import NamusKitLanguage

/// The built-in effects of 8.11.2, by effect area: what each takes, whether it finishes later, and its result.
enum Effects {
    /// The permissions `permission.request` asks for: the six of 0.1 §8, read from the 0.1 format's own kit, so the
    /// two can never differ.
    static let permissions = SystemPermission.allCases.map(\.rawValue)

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
        /// A string literal: a permission's name, one of ``Effects/permissions``.
        case permission
    }

    /// One built-in effect.
    struct Effect: Hashable, Sendable {
        /// What it takes.
        let arguments: Arguments
        /// Whether it finishes later, written `try await`.
        let finishesLater: Bool
        /// Its result, when it has one.
        let result: StaticType?
    }

    /// The effects of each area, by name.
    static let byArea: [EffectArea: [String: Effect]] = [
        .state: ["reset": Effect(arguments: .state, finishesLater: false, result: nil)],
        .navigate: [
            "push": Effect(arguments: .screenCall, finishesLater: false, result: nil),
            "present": Effect(arguments: .screenCall, finishesLater: false, result: nil),
            "back": Effect(arguments: .none, finishesLater: false, result: nil),
            "dismiss": Effect(arguments: .none, finishesLater: false, result: nil),
            "tab": Effect(arguments: .tab, finishesLater: false, result: nil)
        ],
        .alert: ["show": Effect(arguments: .alert, finishesLater: false, result: nil)],
        .theme: ["choose": Effect(arguments: .themeID, finishesLater: false, result: nil)],
        .data: [
            "reload": Effect(arguments: .source, finishesLater: true, result: nil),
            "loadMore": Effect(arguments: .source, finishesLater: true, result: nil)
        ],
        .link: ["open": Effect(arguments: .link, finishesLater: true, result: nil)],
        .share: ["show": Effect(arguments: .share, finishesLater: true, result: nil)],
        .permission: ["request": Effect(arguments: .permission, finishesLater: true, result: .bool)]
    ]
}
