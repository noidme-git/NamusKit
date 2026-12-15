/// Something a kit, or the app's own Swift, can do for an app, offered to definitions under a qualified name, such as
/// `message.send` or `purchase.buy`.
///
/// The kit that owns the behaviour registers it into Core's `Registry` at start-up, beside the service it calls. A
/// definition can use a capability only when the manifest declares it, the vocabulary registers it, and the event that
/// runs it is allowed by its ``Trigger-swift.enum``: by default only a person's own action, such as a tap. One that
/// spends money, reaches other people, or uses the camera, the microphone or the location always needs one: the
/// ``Vocabulary`` refuses it with the trigger ``Trigger-swift.enum/anyEvent``.
///
/// A call that runs past its ``Timeout-swift.enum`` fails: the renderer's standard one unless the capability states a
/// time of its own, or none for one that waits on the person, such as a purchase whose system sheet they're reading.
///
/// ```swift
/// registry.add(Capability("message.send",
///     parameters: [
///         ParameterDeclaration("conversationID", .id),
///         ParameterDeclaration("text", .string, isSensitive: true)
///     ],
///     effects: [.communication]) { invocation in
///         try await messenger.send(invocation)
///         return .null
///     })
/// ```
public struct Capability: Sendable {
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

        /// The effects a person must start themselves, never an event such as a screen appearing.
        static let needsPersonsAction: Set<Effect> = [.money, .communication, .camera, .microphone, .location]
    }

    /// Which events may run a capability.
    public enum Trigger: String, Hashable, Sendable {
        /// Only a person's own action, in the same action list: a tap, a submit, a pull to refresh, an alert's
        /// button. The default, so an `appear` can't start a purchase or a call.
        case userAction
        /// Any event, such as a screen appearing, as marking a conversation read must. A kit opts in explicitly,
        /// and only for a capability without an effect a person must start.
        case anyEvent
    }

    /// Whether calls may overlap.
    public enum Exclusivity: String, Hashable, Sendable {
        /// One call at a time: a second while one runs is refused. The default for money and communication.
        case exclusive
        /// Calls may overlap. The default for everything else.
        case concurrent
    }

    /// How long a call may run before the renderer gives up on it as failed, so one that never returns can't keep
    /// the person's next tap waiting.
    public enum Timeout: Hashable, Sendable {
        /// The renderer's standard time, the same for every capability that states none. The default.
        case standard
        /// A time of the capability's own: longer than the standard for one that waits on a slow service, shorter
        /// for one that should be quick. It's longer than no time: the ``Vocabulary`` refuses a time of zero or
        /// less, at which every call would fail.
        case after(Duration)
        /// No time limit, for a capability that waits on the person, such as a purchase whose system sheet they're
        /// reading. A call still ends when it's cancelled, as when the person leaves the screen, and a list that runs
        /// as its screen leaves, where no one would answer it, never starts one: the action ends at once, cancelled.
        case never
    }

    /// Whether a capability's result holds personal data, which decides where `then` may put it.
    public enum ResultSensitivity: String, Hashable, Sendable {
        /// The result is as sensitive as what the capability was given: sensitive when any argument is, since a
        /// result computed from personal data, such as a search's matches, holds it. The kit that registers the
        /// capability states it, for a result computed only from what it was given.
        case followsArguments
        /// The result always holds personal data, such as a contact a person picks. The default: a result whose
        /// registration doesn't say how sensitive it is is treated as personal data.
        case always
        /// The result never holds personal data, whatever the capability was given, such as whether a purchase went
        /// through. The kit that registers the capability vouches for it.
        case never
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
    public let parameters: [ParameterDeclaration]
    /// The type of its result, which `then` reads as `result`; nil for none.
    public let result: ValueType?
    /// Whether its result holds personal data. A record field the result's type marks sensitive is sensitive
    /// whatever this says.
    public let resultSensitivity: ResultSensitivity
    /// What it touches.
    public let effects: Set<Effect>
    /// Which events may run it.
    public let trigger: Trigger
    /// The system permission it needs; nil for none.
    public let permission: SystemPermission?
    /// Whether calls may overlap.
    public let exclusivity: Exclusivity
    /// How long a call may run.
    public let timeout: Timeout
    /// The work, in the owning kit's Swift.
    public let perform: @Sendable (Invocation) async throws -> Value

    /// A capability.
    ///
    /// - Parameters:
    ///   - resultSensitivity: Whether the result holds personal data; nil for the default,
    ///     ``ResultSensitivity-swift.enum/always``, so a result whose registration doesn't say is treated as personal
    ///     data. Only an explicit ``ResultSensitivity-swift.enum/followsArguments`` or
    ///     ``ResultSensitivity-swift.enum/never`` lets a result go where personal data may not.
    ///   - exclusivity: Whether calls may overlap; nil for the default, ``Exclusivity-swift.enum/exclusive`` when
    ///     `effects` hold money or communication, and ``Exclusivity-swift.enum/concurrent`` otherwise.
    ///   - timeout: How long a call may run: the renderer's standard time unless the capability states its own, or
    ///     ``Timeout-swift.enum/never`` for one that waits on the person.
    public init(
        _ name: QualifiedName,
        parameters: [ParameterDeclaration] = [],
        result: ValueType? = nil,
        resultSensitivity: ResultSensitivity? = nil,
        effects: Set<Effect>,
        trigger: Trigger = .userAction,
        permission: SystemPermission? = nil,
        exclusivity: Exclusivity? = nil,
        timeout: Timeout = .standard,
        perform: @escaping @Sendable (Invocation) async throws -> Value
    ) {
        self.name = name
        self.parameters = parameters
        self.result = result
        self.resultSensitivity = resultSensitivity ?? .always
        self.effects = effects
        self.trigger = trigger
        self.permission = permission
        self.exclusivity = exclusivity
            ?? (effects.isDisjoint(with: [.money, .communication]) ? .concurrent : .exclusive)
        self.timeout = timeout
        self.perform = perform
    }

    /// The capabilities the renderer provides itself. A manifest must declare each it uses, like any other, but no
    /// kit registers them: their arguments are checked against the endpoint, link or permission they name.
    static let builtInNames: Set<QualifiedName> = ["api.send", "link.open", "share.show", "permission.request"]
}

extension Capability.ResultSensitivity {
    /// Whether a result is sensitive, given whether any value that produced it was: the one rule for a capability's
    /// result and an endpoint's response.
    func isSensitive(givenSensitiveArguments: Bool) -> Bool {
        switch self {
        case .followsArguments: givenSensitiveArguments
        case .always: true
        case .never: false
        }
    }
}
