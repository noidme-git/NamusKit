import Foundation
import NamusKitApp

/// Opens the links that lead inside the app through NamusKitApp's `AppModel`: its route table checks each link against
/// the app's link origins and its route's rules, then opens the route.
///
/// ```swift
/// let model = AppModel(modules: [messagesModule, renderer])
/// renderer.app.inAppLinks = RouteLinkOpener(model)
/// ```
///
/// It doesn't keep the model, which the app keeps, so the renderer the model starts holds no cycle back to it; once
/// the model has gone, it opens nothing. It doesn't log: the model writes each link it opens or refuses under
/// "app.routes", and the renderer each one that didn't open.
public struct RouteLinkOpener: InAppLinkOpener {
    private weak var model: AppModel?

    /// An opener going through `model`'s route table.
    public init(_ model: AppModel) {
        self.model = model
    }

    /// Opens `url` through the model's route table, as a link the app opened itself.
    ///
    /// - Returns: True when a route opened it, or waits for the app to start; false when the table refused it or the
    ///   model has gone.
    public func open(_ url: URL) async -> Bool {
        guard let model else { return false }
        return switch await model.open(url, from: .app) {
        case .opened, .deferred: true
        case .rejected: false
        }
    }
}
