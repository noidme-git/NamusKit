import NamusKitCore
import SwiftUI

/// What an icon button writes to the log, under "ui.icon-button": a tap, through ``IconButton/tap(log:)``.
struct IconButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.icon-button"

    /// Events written to `log`, under the icon button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the button.
    func tapped(style: IconButton.Style, role: ButtonRole?) {
        log.info("tapped style=\(public: style.kind.name) role=\(public: Self.name(of: role))")
    }

    /// The role's name: "none" without one.
    static func name(of role: ButtonRole?) -> String {
        guard let role else { return "none" }
        return switch role {
        case .destructive: "destructive"
        case .cancel: "cancel"
        case .confirm: "confirm"
        case .close: "close"
        default: "other"
        }
    }
}
