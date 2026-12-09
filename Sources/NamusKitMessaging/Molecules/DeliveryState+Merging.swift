import NamusKitSync

extension DeliveryState {
    /// Whether a receipt brought the state: delivered or read. Such a state never goes back.
    var isAcknowledged: Bool {
        self >= .delivered
    }

    /// The state after `newer` comes for a participant now in this one.
    ///
    /// An outbox update carries an item's state now, so it replaces a state no receipt has reached yet, a failure
    /// included: an item sent afresh after it failed starts over. Once a receipt counted, only a further receipt
    /// moves the state on, so repeated, late and out-of-order receipts and updates never take a message back.
    func merging(_ newer: DeliveryState) -> DeliveryState {
        guard isAcknowledged else { return newer }
        return newer.isAcknowledged ? max(self, newer) : self
    }

    /// The state of a message as a whole: the first failure among `states`, or else the least advanced of them; nil
    /// for no state.
    static func overall(of states: some Sequence<DeliveryState>) -> DeliveryState? {
        var least: DeliveryState?
        for state in states {
            if case .failed = state { return state }
            least = least.map { min($0, state) } ?? state
        }
        return least
    }

    /// A small number that stands for the state in a store.
    var storageCode: Int {
        switch self {
        case .queued: 0
        case .sending: 1
        case .accepted: 2
        case .failed(.expired): 3
        case .failed(.refused): 4
        case .failed(.evicted): 5
        case .delivered: 6
        case .read: 7
        }
    }

    /// The state a ``storageCode`` stands for; nil for a code no version of the kit writes.
    init?(storageCode: Int) {
        switch storageCode {
        case 0: self = .queued
        case 1: self = .sending
        case 2: self = .accepted
        case 3: self = .failed(.expired)
        case 4: self = .failed(.refused)
        case 5: self = .failed(.evicted)
        case 6: self = .delivered
        case 7: self = .read
        default: return nil
        }
    }
}

extension DeliveryState {
    /// The state's name, for logs.
    var logName: String {
        switch self {
        case .queued: "queued"
        case .sending: "sending"
        case .accepted: "accepted"
        case .failed(.expired): "failed (expired)"
        case .failed(.refused): "failed (refused)"
        case .failed(.evicted): "failed (evicted)"
        case .delivered: "delivered"
        case .read: "read"
        }
    }
}

extension Outbox.Receipt {
    /// The receipt's name, for logs.
    var logName: String {
        switch self {
        case .delivered: "delivered"
        case .read: "read"
        }
    }
}
