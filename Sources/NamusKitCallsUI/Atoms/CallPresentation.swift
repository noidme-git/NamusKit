/// How an app shows its call: the full call screen, a bar to return to it, a small floating tile, or nothing.
///
/// A ``CallScreenModel`` keeps it in ``CallScreenModel/presentation``, by its ``CallPresentationPolicy``: the screen
/// for a call ringing here or one the person is on, the bar or the tile once they minimize it, and nothing while
/// there's no call or one rings on the system's own call screen.
///
/// ```swift
/// switch model.presentation {
/// case .fullScreen: CallScreen(model: model)
/// case .bar: ReturnToCallBar(model: model)
/// case .tile: FloatingVideoTile(model: model)
/// case .hidden: EmptyView()
/// }
/// ```
public enum CallPresentation: Sendable, Hashable, CaseIterable {
    /// Nothing shows: there's no call, or the one ringing rings on the system's call screen.
    case hidden
    /// The full call screen.
    case fullScreen
    /// A minimized call: a bar across the app that returns to the call when tapped.
    case bar
    /// A minimized video call that's through: a small tile of the video, floating over the app.
    case tile

    /// The presentation's name, for logs.
    var logName: String {
        switch self {
        case .hidden: "hidden"
        case .fullScreen: "full screen"
        case .bar: "bar"
        case .tile: "tile"
        }
    }
}
