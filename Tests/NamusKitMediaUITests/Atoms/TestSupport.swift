import Foundation
import NamusKitMedia
import NamusKitMediaUI
import Synchronization

/// The date the tests start at: NamusKitTesting's `ManualClock` default, 1 January 2026, 00:00 UTC, a Thursday.
let testStartDate = Date(timeIntervalSince1970: 1_767_225_600)

/// The date `seconds` after the tests' start.
func at(_ seconds: Double) -> Date {
    testStartDate.addingTimeInterval(seconds)
}

/// A day, in seconds.
let day: Double = 24 * 60 * 60

/// A Gregorian calendar in UTC, so days break at the same moment wherever the tests run.
let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
}()

/// An item for the tests. Its identifier holds "zebra", so a log that wrote it in the clear would show.
func makeItem(
    _ name: String,
    kind: MediaKind = .photo,
    date: Date = testStartDate,
    pixelSize: PixelSize? = nil,
    duration: Duration? = nil,
    byteCount: Int? = 1_000,
    isOnDevice: Bool = false,
    allowsExport: Bool = true,
    isConcealed: Bool = false
) -> MediaItem {
    MediaItem(
        id: "zebra-\(name)",
        kind: kind,
        date: date,
        pixelSize: pixelSize,
        duration: duration,
        byteCount: byteCount,
        isOnDevice: isOnDevice,
        allowsExport: allowsExport,
        isConcealed: isConcealed
    )
}

/// What the tests' service throws when told to fail.
enum TestError: Error, Equatable {
    /// The network went away.
    case offline
    /// The person didn't let the app add photos.
    case notAllowed
}

/// A ``MediaService`` the tests drive by hand: each download waits until the test reports its progress and ends it, and
/// each action does what the test set up, once the test releases it when it's held.
final class ScriptedMediaService: MediaService {
    /// A download waiting for the test.
    private struct PendingDownload {
        let progress: @Sendable (Double) -> Void
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var downloads: [MediaItem.ID: PendingDownload] = [:]
        var downloadCalls: [MediaItem.ID] = []
        var cancelledDownloads: [MediaItem.ID] = []
        var calls: [(MediaAction, MediaItem.ID)] = []
        var errors: [MediaAction: any Error] = [:]
        var heldActions: Set<MediaAction> = []
        var waiting: [MediaAction: CheckedContinuation<Void, Never>] = [:]
        var fileURL = URL(filePath: "/tmp/zebra-holiday.jpg")
        var ignoresCancellation = false
    }

    private let state = Mutex(State())

    // MARK: MediaService

    func download(_ item: MediaItem, progress: @escaping @Sendable (Double) -> Void) async throws {
        let id = item.id
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let isCancelled = state.withLock { state in
                    state.downloadCalls.append(id)
                    guard !Task.isCancelled else { return true }
                    state.downloads[id] = PendingDownload(progress: progress, continuation: continuation)
                    return false
                }
                if isCancelled {
                    continuation.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            let pending = state.withLock { state in
                state.cancelledDownloads.append(id)
                return state.ignoresCancellation ? nil : state.downloads.removeValue(forKey: id)
            }
            pending?.continuation.resume(throwing: CancellationError())
        }
    }

    func saveCopy(of item: MediaItem) async throws {
        try await perform(.save, on: item)
    }

    func fileURL(for item: MediaItem) async throws -> URL {
        try await perform(.share, on: item)
        return state.withLock { $0.fileURL }
    }

    func remove(_ item: MediaItem) async throws {
        try await perform(.remove, on: item)
    }

    private func perform(_ action: MediaAction, on item: MediaItem) async throws {
        let isHeld = state.withLock { state in
            state.calls.append((action, item.id))
            return state.heldActions.contains(action)
        }
        if isHeld {
            await withCheckedContinuation { continuation in
                state.withLock { $0.waiting[action] = continuation }
            }
        }
        if let error = state.withLock({ $0.errors[action] }) {
            throw error
        }
    }

    // MARK: Driving downloads

    /// The items whose download was asked for, in order, once for each time.
    var downloadCalls: [MediaItem.ID] {
        state.withLock { $0.downloadCalls }
    }

    /// The items whose download task was cancelled, in order.
    var cancelledDownloads: [MediaItem.ID] {
        state.withLock { $0.cancelledDownloads }
    }

    /// Whether downloads go on when their task is cancelled, as a service that doesn't stop for cancellation's do,
    /// until the test ends them.
    var ignoresCancellation: Bool {
        get { state.withLock { $0.ignoresCancellation } }
        set { state.withLock { $0.ignoresCancellation = newValue } }
    }

    /// Whether a download of `id` waits for the test.
    func isDownloading(_ id: MediaItem.ID) -> Bool {
        state.withLock { $0.downloads[id] != nil }
    }

    /// Reports that `fraction` of `id`'s download has arrived.
    func reportProgress(_ fraction: Double, for id: MediaItem.ID) {
        let pending = state.withLock { $0.downloads[id] }
        pending?.progress(fraction)
    }

    /// Ends `id`'s download: the file is on the device.
    func finishDownload(_ id: MediaItem.ID) {
        let pending = state.withLock { $0.downloads.removeValue(forKey: id) }
        pending?.continuation.resume()
    }

    /// Ends `id`'s download with `error`.
    func failDownload(_ id: MediaItem.ID, with error: any Error) {
        let pending = state.withLock { $0.downloads.removeValue(forKey: id) }
        pending?.continuation.resume(throwing: error)
    }

    // MARK: Driving actions

    /// The actions asked for, in order, with their items.
    var calls: [(action: MediaAction, id: MediaItem.ID)] {
        state.withLock { state in state.calls.map { (action: $0.0, id: $0.1) } }
    }

    /// The items `action` was asked for, in order.
    func calls(of action: MediaAction) -> [MediaItem.ID] {
        calls.filter { $0.action == action }.map(\.id)
    }

    /// Makes `action` throw `error` from now on, or succeed for nil.
    func setError(_ error: (any Error)?, for action: MediaAction) {
        state.withLock { $0.errors[action] = error }
    }

    /// Makes `action` wait for ``release(_:)`` from now on.
    func hold(_ action: MediaAction) {
        state.withLock { _ = $0.heldActions.insert(action) }
    }

    /// Whether a held `action` waits for the test.
    func isWaiting(_ action: MediaAction) -> Bool {
        state.withLock { $0.waiting[action] != nil }
    }

    /// Lets a held `action` go on, and stops holding it.
    func release(_ action: MediaAction) {
        let waiting = state.withLock { state in
            state.heldActions.remove(action)
            return state.waiting.removeValue(forKey: action)
        }
        waiting?.resume()
    }

    /// The file ``fileURL(for:)`` returns.
    var fileURL: URL {
        state.withLock { $0.fileURL }
    }
}

/// How many turns other tasks get before a test decides: far beyond what any change here takes.
let settleTurns = 10_000

/// Lets other tasks run until `condition` holds, without sleeping: true once it holds, false if it never does within
/// ``settleTurns`` turns.
@MainActor
func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
    for _ in 0..<settleTurns {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// Lets other tasks run for a while, for a test that checks something doesn't happen: as many turns as
/// ``eventually(_:)`` allows a change that does happen.
@MainActor
func settle() async {
    for _ in 0..<settleTurns {
        await Task.yield()
    }
}
