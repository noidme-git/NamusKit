/// Something a kit, or the app's own Swift, can do for an app, offered to definitions under a qualified name, such as
/// `message.send` or `purchase.buy`.
///
/// The kit that owns the behaviour registers it into Core's `Registry` at start-up, beside the service it calls. A
/// definition can use a capability only when the manifest declares it, the vocabulary registers it, and the event that
/// runs it is allowed by its ``Trigger-swift.enum``: by default only a person's own action, such as a tap.
///
/// ```swift
/// registry.add(Capability("message.send",
///     parameters: [Parameter("conversationID", .id), Parameter("text", .string, isSensitive: true)],
///     effects: [.communication]) { invocation in
///         try await messenger.send(invocation)
///         return .null
///     })
/// ```
public struct Capability: Identifiable, Sendable {
    /// What a capability touches outside the app.
    public enum Effect: String, Hashable, Sendable, CaseIterable {
        /// Sends something to other people.
        case communication
        /// Spends money.
        case money
        /// Reads or shares the device's location.
        case location
        /// Reads or changes the person's contacts.
        case contacts
        /// Uses the camera.
        case camera
        /// Uses the microphone.
        case microphone
        /// Reaches the network.
        case network
        /// Changes what the device keeps.
        case storage
    }

    /// Which events may run a capability.
    public enum Trigger: String, Hashable, Sendable {
        /// Only a person's own action, in the same action list: a tap, a submit, a pull to refresh, an alert's
        /// button. The default, so an `appear` can't start a purchase or a call.
        case userAction
        /// Any event, such as a screen appearing, as marking a conversation read must. A kit opts in explicitly.
        case anyEvent
    }

    /// How many calls may run at once.
    public enum Concurrency: String, Hashable, Sendable {
        /// One: a second call while one runs is refused. The default for money and calls.
        case one
        /// Any number.
        case many
    }

    /// One call: the arguments, typed and checked.
    public struct Invocation: Sendable {
        /// The arguments by parameter name. A parameter given no value is absent.
        public let arguments: [Identifier: Value]

        /// An invocation.
        public init(arguments: [Identifier: Value]) {
            self.arguments = arguments
        }
    }

    /// The capability's name; the first part names the area that owns it.
    public let name: QualifiedName
    /// Its parameters. Only those marked sensitive accept sensitive values.
    public let parameters: [Parameter]
    /// The type of its result, which `then` reads as `result`; nil for none.
    public let result: ValueType?
    /// What it touches.
    public let effects: Set<Effect>
    /// Which events may run it.
    public let trigger: Trigger
    /// The system permission it needs; nil for none.
    public let permission: SystemPermission?
    /// How many calls may run at once.
    public let concurrency: Concurrency
    /// The work, in the owning kit's Swift.
    public let perform: @Sendable (Invocation) async throws -> Value

    /// The capability's name, which identifies it in a registry.
    public var id: QualifiedName { name }

    /// A capability.
    public init(
        _ name: QualifiedName,
        parameters: [Parameter] = [],
        result: ValueType? = nil,
        effects: Set<Effect>,
        trigger: Trigger = .userAction,
        permission: SystemPermission? = nil,
        concurrency: Concurrency = .many,
        perform: @escaping @Sendable (Invocation) async throws -> Value
    ) {
        self.name = name
        self.parameters = parameters
        self.result = result
        self.effects = effects
        self.trigger = trigger
        self.permission = permission
        self.concurrency = concurrency
        self.perform = perform
    }

    /// The capabilities the renderer provides itself. A manifest must declare each it uses, like any other, but no
    /// kit registers them: their arguments are checked against the endpoint, link or permission they name.
    static let builtInNames: Set<QualifiedName> = ["api.send", "link.open", "share.show", "permission.request"]
}
