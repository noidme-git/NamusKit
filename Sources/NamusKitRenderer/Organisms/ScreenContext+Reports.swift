import NamusKitCore
import NamusKitLanguage

extension ScreenContext {
    /// Writes that the node at `path` drew its fallback for `reason`: at warning under "renderer.nodes", by the
    /// reason's kind and the node's path, at most once per the limits' `repeatedLogInterval` for the same node of the
    /// same screen.
    func reportFallback(_ reason: FallbackReason, at path: JSONPointer) {
        guard runtime.throttle.allows("fallback|\(sessionKey)|\(path)") else { return }
        nodeLog.warning("Drew a fallback for \(public: path.description): \(public: reason.kind)")
    }

    /// Writes that the `ForEach` at `path` dropped `count` rows: at warning under "renderer.nodes", at most once per
    /// the limits' `repeatedLogInterval` for the same node of the same screen.
    func reportDroppedRows(_ count: Int, at path: JSONPointer) {
        guard count > 0, runtime.throttle.allows("rows|\(sessionKey)|\(path)") else { return }
        nodeLog.warning(
            "Dropped \(count) row(s) of \(public: path.description): no key, a repeated key, or too many"
        )
    }

    /// The screen's identifier, not its instance's: the throttle keeps one entry per screen and node however many
    /// times the screen is shown, so it never grows with a long run.
    private var sessionKey: String {
        session?.instance.screen.rawValue ?? "-"
    }

    private var nodeLog: Log {
        var log = runtime.configuration.log
        log.category = "renderer.nodes"
        return log
    }
}
