/// A screen an app draws in its own Swift, such as a camera or a video call, that definitions navigate to by
/// identifier with typed parameters. It's compiled into the app, so it's reviewed code, never downloaded.
public struct NativeScreen: Identifiable, Hashable, Sendable {
    /// The screen's identifier, which `navigate.push` names.
    public let id: Identifier
    /// Its parameters.
    public let parameters: [Parameter]

    /// A native screen.
    public init(_ id: Identifier, parameters: [Parameter] = []) {
        self.id = id
        self.parameters = parameters
    }
}
