/// The built-in effects of the language (spec 8.11.2), each by its two names: an effect area and the effect's own
/// name, as in `navigate.back`.
///
/// An effect runs in an action, from an event. Where a view goes, a call such as `navigate.back()` reads as a
/// component call that can't be one (5.11, A17), and its two names make it N1052 rather than N1038 (A25). The parser
/// reads no vocabulary and no other file, so this table is all it knows of effects: an endpoint's or a capability's
/// call there stays N1038. How an effect is spelled is this table's alone.
public enum BuiltInEffect: String, CaseIterable, Sendable {
    /// `state.reset(x)`: a state back to its initial value.
    case stateReset = "state.reset"
    /// `navigate.push(S(…))`: a screen pushed.
    case navigatePush = "navigate.push"
    /// `navigate.present(S(…), style: …)`: a screen presented.
    case navigatePresent = "navigate.present"
    /// `navigate.back()`: back to the screen before.
    case navigateBack = "navigate.back"
    /// `navigate.dismiss()`: a presented screen dismissed.
    case navigateDismiss = "navigate.dismiss"
    /// `navigate.tab(t)`: a tab chosen.
    case navigateTab = "navigate.tab"
    /// `alert.show(a)`: an alert of the screen shown.
    case alertShow = "alert.show"
    /// `theme.choose(t)`: a theme chosen.
    case themeChoose = "theme.choose"
    /// `data.reload(s)`: a source loaded again.
    case dataReload = "data.reload"
    /// `data.loadMore(s)`: a source's next page loaded.
    case dataLoadMore = "data.loadMore"
    /// `link.open(l, …)`: a link opened.
    case linkOpen = "link.open"
    /// `share.show(…)`: text or a link shared.
    case shareShow = "share.show"
    /// `permission.request(p)`: a permission asked for.
    case permissionRequest = "permission.request"

    /// The effect whose two names are `area` and `name`, such as `navigate` and `back`, or nil when no effect is.
    public init?(area: String, name: String) {
        self.init(rawValue: area + "." + name)
    }

    /// The effect area, its first name, such as `navigate`.
    public var area: String {
        String(rawValue.prefix { $0 != "." })
    }

    /// The effect's own name, its second, such as `back`.
    public var name: String {
        String(rawValue.drop { $0 != "." }.dropFirst())
    }

    /// The effect areas: the first name of each effect. Each is a name the language keeps (spec 8.3).
    public static let areas = Set(allCases.map(\.area))
}
