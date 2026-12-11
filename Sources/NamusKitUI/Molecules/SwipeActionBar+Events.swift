import NamusKitCore

/// What a swipe action bar writes to the log, under "ui.swipe-action-bar": each button a person taps, each button the
/// app enables or disables, and each change of a button's allowance by its band, never the count, by kind; an app's
/// own by its identifier, redacted.
struct SwipeActionBarEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.swipe-action-bar"

    /// Events written to `log`, under the bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the button of `kind`.
    func tapped(_ kind: SwipeActionBar.Kind) {
        if case .custom(let id, _, _) = kind {
            log.info("actionTapped kind=custom id=\(redacted: id)")
        } else {
            log.info("actionTapped kind=\(public: SwipeActionBarLook.name(of: kind))")
        }
    }

    /// The app enabled or disabled the button of `kind`.
    func enabledChanged(_ kind: SwipeActionBar.Kind, isEnabled: Bool) {
        if case .custom(let id, _, _) = kind {
            log.debug("enabled kind=custom id=\(redacted: id) isEnabled=\(isEnabled)")
        } else {
            log.debug("enabled kind=\(public: SwipeActionBarLook.name(of: kind)) isEnabled=\(isEnabled)")
        }
    }

    /// The allowance of the button of `kind` moved into `band`: never the count.
    func quotaChanged(_ kind: SwipeActionBar.Kind, band: Quota.Band) {
        if case .custom(let id, _, _) = kind {
            log.debug("quota kind=custom id=\(redacted: id) band=\(name: band)")
        } else {
            log.debug("quota kind=\(public: SwipeActionBarLook.name(of: kind)) band=\(name: band)")
        }
    }
}
