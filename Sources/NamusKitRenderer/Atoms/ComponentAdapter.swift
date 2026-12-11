import NamusKitLanguage
import SwiftUI

/// Draws a component an app or a kit adds to the language: its schema, which the validator checks definitions
/// against, and the view that draws a node of it.
///
/// The renderer draws its own components with adapters of its own; this is for the rest, such as a kit's product
/// tile or an app's video view. It's compiled into the app, so it's reviewed code, never downloaded:
///
/// ```swift
/// let tile = ComponentAdapter(
///     ComponentSchema("app.VideoTile", properties: [.value("title", .text, isRequired: true)], events: [.tap])
/// ) { node in
///     VideoTile(title: node.properties.text("title") ?? "") { node.perform("tap") }
/// }
/// ```
///
/// The view is wrapped in `AnyView`, here and only here: the renderer's own components keep their concrete types.
public struct ComponentAdapter: Sendable {
    /// The component's properties, slots, events and accessibility rule.
    public let schema: ComponentSchema
    /// Draws a node of the component.
    let makeView: @MainActor @Sendable (ResolvedNode) -> AnyView

    /// An adapter for the component `schema` describes, drawn by `content`.
    public init<Content: View>(
        _ schema: ComponentSchema,
        @ViewBuilder content: @escaping @MainActor @Sendable (ResolvedNode) -> Content
    ) {
        self.schema = schema
        makeView = { AnyView(content($0)) }
    }
}

/// Draws a screen the app draws in Swift, such as a camera or a call, that definitions navigate to with typed
/// parameters.
///
/// ```swift
/// let camera = NativeScreenAdapter(NativeScreen("camera", parameters: [ParameterDeclaration("purpose", .string)])) {
///     arguments in
///     CameraScreen(purpose: arguments["purpose"])
/// }
/// ```
public struct NativeScreenAdapter: Sendable {
    /// The screen's identifier and parameters.
    public let screen: NativeScreen
    /// Draws the screen from its arguments.
    let makeView: @MainActor @Sendable ([Identifier: Value]) -> AnyView

    /// An adapter for `screen`, drawn by `content` from the arguments navigation gave it, each already checked
    /// against its parameter's type.
    public init<Content: View>(
        _ screen: NativeScreen,
        @ViewBuilder content: @escaping @MainActor @Sendable (_ arguments: [Identifier: Value]) -> Content
    ) {
        self.screen = screen
        makeView = { AnyView(content($0)) }
    }
}
