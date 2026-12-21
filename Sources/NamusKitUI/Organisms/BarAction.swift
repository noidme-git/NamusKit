import SwiftUI

/// An action a bar offers: its title, an optional symbol, its role, whether it can be taken now and why not, and what
/// it does.
///
/// ```swift
/// BarAction("Buy now") { buy() }
/// BarAction("Add to cart", systemImage: "cart.badge.plus") { add() }
/// BarAction("Decline", role: .destructive) { decline() }
/// BarAction("Place order", isEnabled: cart.address != nil) { placeOrder() }
/// BarAction("Return", disabledReason: order.canReturn ? nil : Text("Return window closed on 2 Dec")) { startReturn() }
/// ```
///
/// An action the app gives a reason for can't be taken, whatever `isEnabled` says: an ``ActionBar`` dims it, writes
/// the reason under the bar and has VoiceOver read it as the action's hint, as `disabledReason(_:)` does for any
/// button.
public struct BarAction {
    let title: Text
    let systemImage: String?
    let role: ButtonRole?
    /// Whether it can be taken now: as the app's `isEnabled` says, and only while there's no reason it can't.
    let isEnabled: Bool
    /// Why it can't be taken now, in the app's words; nil where it can, or where the app gives no reason.
    let disabledReason: Text?
    let perform: () -> Void

    /// Creates an action titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the action does, such as "Buy now".
    ///   - systemImage: An SF Symbol before the title; none by default.
    ///   - role: The action's role, such as destructive; none by default.
    ///   - isEnabled: Whether it can be taken now: disabled, its button is dimmed and takes no taps, while the bar's
    ///     other action stays live; enabled by default.
    ///   - disabledReason: Why it can't be taken now, such as "Return window closed on 2 Dec": giving one disables it,
    ///     as `isEnabled: false` does, and the bar writes it under itself and has VoiceOver read it as the action's
    ///     hint; none by default.
    ///   - action: What it does.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        disabledReason: Text? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleKey),
            systemImage: systemImage,
            role: role,
            isEnabled: isEnabled,
            disabledReason: disabledReason,
            perform: action
        )
    }

    /// Creates an action titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        disabledReason: Text? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleResource),
            systemImage: systemImage,
            role: role,
            isEnabled: isEnabled,
            disabledReason: disabledReason,
            perform: action
        )
    }

    /// Creates an action titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        disabledReason: Text? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(title),
            systemImage: systemImage,
            role: role,
            isEnabled: isEnabled,
            disabledReason: disabledReason,
            perform: action
        )
    }

    /// Creates an action titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        disabledReason: Text? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: title,
            systemImage: systemImage,
            role: role,
            isEnabled: isEnabled,
            disabledReason: disabledReason,
            perform: action
        )
    }

    private init(
        title: Text,
        systemImage: String?,
        role: ButtonRole?,
        isEnabled: Bool,
        disabledReason: Text?,
        perform: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        // A reason it can't be taken is the app's word that it can't.
        self.isEnabled = isEnabled && disabledReason == nil
        self.disabledReason = disabledReason
        self.perform = perform
    }
}
