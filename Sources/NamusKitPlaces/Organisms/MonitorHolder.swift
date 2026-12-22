import Foundation
import NamusKitCore
import Synchronization

/// Makes a source's region monitor once, however many ask for it at once, and passes on its events.
final class MonitorHolder: Sendable {
    private struct State {
        var making: Task<any RegionMonitor, Never>?
        var listening: Task<Void, Never>?
        var onUpdate: (@Sendable (RegionUpdate) -> Void)?
    }

    private let system: any LocationSystem
    private let name: String
    private let log: Log
    private let state = Mutex(State())

    init(system: any LocationSystem, name: String, log: Log) {
        self.system = system
        self.name = name
        self.log = log
    }

    deinit {
        state.withLock { state in
            state.listening?.cancel()
        }
    }

    /// Where the monitor's events go.
    var onUpdate: (@Sendable (RegionUpdate) -> Void)? {
        get { state.withLock { $0.onUpdate } }
        set { state.withLock { $0.onUpdate = newValue } }
    }

    /// The monitor, made the first time it's needed, with a task passing on its events.
    func monitor() async -> any RegionMonitor {
        let (making, isNew) = state.withLock { state -> (Task<any RegionMonitor, Never>, Bool) in
            if let making = state.making {
                return (making, false)
            }
            let system = system
            let name = name
            let making = Task { await system.makeMonitor(named: name) }
            state.making = making
            return (making, true)
        }
        let monitor = await making.value
        if isNew {
            listen(to: monitor)
        }
        return monitor
    }

    private func listen(to monitor: any RegionMonitor) {
        let log = log
        let task = Task { [weak self] in
            do {
                for try await event in await monitor.events() {
                    Self.note(event.diagnostics, for: event.update.identifier, in: log)
                    self?.onUpdate?(event.update)
                }
            } catch {
                log.error("The system's region events failed: \(error)")
            }
        }
        state.withLock { $0.listening = task }
    }

    /// Logs each flag the system set on an event for the region `identifier`, never where: at error when it can't
    /// watch the region at all, warning when it can't watch it as asked, and debug for the rest.
    static func note(_ diagnostics: SystemDiagnostics, for identifier: String, in log: Log) {
        for description in SystemDiagnostics.descriptions where diagnostics.contains(description.flag) {
            let level: LogLevel = switch description.flag {
            case .conditionLimitExceeded, .conditionUnsupported: .error
            case _ where SystemDiagnostics.blockingRegions.contains(description.flag): .warning
            default: .debug
            }
            let name = description.name
            log.write("Watching \(redacted: identifier): \(public: name), \(public: description.meaning)", at: level)
        }
    }
}
