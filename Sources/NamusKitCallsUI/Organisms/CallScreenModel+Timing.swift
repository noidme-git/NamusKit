import Foundation
import NamusKitCalls
import NamusKitCore

// The screen's own timing: "Still connecting…" once a call has connected for the policy's wait, and a call's end going
// after its display time. Both read and wait on the model's stopwatch, never a clock of their own.
extension CallScreenModel {
    /// Notes when each call started connecting, and forgets it once the call is through.
    func trackConnecting() {
        for call in liveCalls {
            switch call.state {
            case .connecting:
                if connectingSince[call.id] == nil {
                    connectingSince[call.id] = stopwatch.elapsed
                }
            case .held:
                break
            default:
                connectingSince[call.id] = nil
            }
        }
    }

    /// Whether the call has connected for longer than the policy's patience.
    func isStillConnecting(_ id: UUID) -> Bool {
        guard let since = connectingSince[id] else { return false }
        return stopwatch.elapsed - since >= presentationPolicy.stillConnectingDelay
    }

    /// Runs the timer that turns "Connecting…" into "Still connecting…" for the shown call, while it's needed.
    func scheduleStillConnecting(_ shown: Call?) {
        guard let shown, shown.state == .connecting, let since = connectingSince[shown.id],
              !isStillConnecting(shown.id) else {
            if stillConnectingCallID != nil {
                stillConnectingCallID = nil
                tasks.cancel(.stillConnecting)
            }
            return
        }
        guard stillConnectingCallID != shown.id else { return }
        stillConnectingCallID = shown.id
        let deadline = since + presentationPolicy.stillConnectingDelay
        let id = shown.id
        tasks.run(.stillConnecting, Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.stillConnectingDeadlinePassed(for: id)
        })
    }

    private func stillConnectingDeadlinePassed(for id: UUID) {
        guard stillConnectingCallID == id else { return }
        stillConnectingCallID = nil
        log.debug("Call \(redacted: id) is still connecting after \(presentationPolicy.stillConnectingDelay)")
        refresh()
    }

    /// Runs the timer that takes the end that shows away, for as long as the policy shows it; none when it stays
    /// until the person closes it.
    func scheduleEndClosing() {
        guard let ending, let callEnding = CallEnding(ending.call) else {
            tasks.cancel(.closingEnd)
            return
        }
        guard let duration = presentationPolicy.displayDuration(of: callEnding, isMinimized: isMinimized) else {
            tasks.cancel(.closingEnd)
            log.debug("The end of call \(redacted: ending.call.id) stays until it's closed")
            return
        }
        let deadline = ending.endedAt + duration
        let id = ending.call.id
        tasks.run(.closingEnd, Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.endDisplayed(for: id)
        })
    }

    private func endDisplayed(for id: UUID) {
        guard ending?.call.id == id else { return }
        ending = nil
        log.debug("The end of call \(redacted: id) has shown its time: it goes")
        refresh()
    }
}
