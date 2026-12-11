import NamusKitCore
import NamusKitLanguage

/// What went wrong while setting up the renderer: a registration it can't accept.
///
/// Running a definition never throws one of these: at run time everything fails closed to a fallback, a refusal or
/// the renderer's own words.
public enum RendererError: Error, Hashable, Sendable {
    /// A component with this type already has an adapter. The first registration is kept, so none can quietly
    /// replace another, the renderer's own included.
    case duplicateComponent(ComponentType)
    /// A native screen with this identifier already has a view.
    case duplicateNativeScreen(Identifier)
    /// The component is one the language itself draws, such as `ForEach`, which no adapter may replace.
    case builtInComponent(ComponentType)
}

extension RendererError: LoggableError {
    /// The case and the name it refused: names are from code, never from a person.
    public var logDescription: String {
        switch self {
        case .duplicateComponent(let type): "RendererError.duplicateComponent \(type)"
        case .duplicateNativeScreen(let id): "RendererError.duplicateNativeScreen \(id)"
        case .builtInComponent(let type): "RendererError.builtInComponent \(type)"
        }
    }
}
