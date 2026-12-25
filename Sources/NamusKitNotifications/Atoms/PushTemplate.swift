/// A kind of push an app's push relay sends: the name of one of its templates, and the classes a pass must allow for
/// it.
///
/// The relay makes every push from a template it holds, so the sender never writes the words, the sound or the
/// topic. Each app names its relay's templates once, beside its ``PushClasses``:
///
/// ```swift
/// extension PushTemplate {
///     static let ring = PushTemplate(name: "ring", classes: .call)
///     static let message = PushTemplate(name: "message", classes: .message)
/// }
///
/// await sender.wake(pass, as: .ring, hint: sealedCall)
/// ```
public struct PushTemplate: Sendable, Hashable {
    /// The template's name, as the relay knows it.
    public let name: String
    /// The classes a pass must allow for a push made from the template.
    public let classes: PushClasses

    /// Creates a template.
    ///
    /// - Parameters:
    ///   - name: The template's name, as the relay knows it.
    ///   - classes: The classes a pass must allow for a push made from it, as the relay checks them.
    /// - Precondition: `classes` isn't empty.
    public init(name: String, classes: PushClasses) {
        precondition(!classes.isEmpty, "A push template needs a class that a pass allows.")
        self.name = name
        self.classes = classes
    }
}
