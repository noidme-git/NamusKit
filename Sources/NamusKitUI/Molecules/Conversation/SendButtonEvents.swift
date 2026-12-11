import NamusKitCore

/// What a send button writes to the log, under "ui.send-button": what people send, save or schedule, and what happens
/// to their recordings. Never what's being sent.
struct SendButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.send-button"

    /// Events written to `log`, under the send button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person sent the draft.
    func sendTapped() {
        log.info("sendTapped")
    }

    /// A person saved the item being edited.
    func saveTapped() {
        log.info("saveTapped")
    }

    /// A person asked to send the draft later.
    func scheduleRequested() {
        log.info("scheduleRequested")
    }

    /// A recording started, asked for by `source`, written by its case's name, as the kit's entries write values.
    func recordStarted(source: ActionSource) {
        let how = switch source {
        case .gesture: "gesture"
        case .accessibilityAction: "accessibilityAction"
        }
        log.info("recordStarted source=\(public: how)")
    }

    /// A person locked the recording.
    func recordLocked() {
        log.info("recordLocked")
    }

    /// A person sent the recording.
    func recordSent() {
        log.info("recordSent")
    }

    /// A recording was thrown away, for `reason`: at info, with why; where it was too short to keep, or the system
    /// took its touch, a warning first.
    func recordCancelled(reason: SendButton.CancelReason) {
        switch reason {
        case .tooShort: log.warning("tooShort")
        case .system: log.warning("touchCancelled")
        case .slid, .dismissed: break
        }
        log.info("recordCancelled reason=\(name: reason)")
    }

    /// A press on Send or Save ended without doing anything: the finger slid off, or the system took the touch.
    func pressAbandoned() {
        log.debug("pressAbandoned")
    }
}
