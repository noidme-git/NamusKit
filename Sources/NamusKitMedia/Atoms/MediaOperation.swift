import Synchronization

/// Work on media that runs in the background, tells how far it has got, and ends with a result: transcoding a video,
/// or hashing a large file into chunks.
///
/// The work starts as soon as the operation is made. Read ``progress`` to show a bar, and await ``output`` for the
/// result:
///
/// ```swift
/// let operation = transcoder.transcode(picked, to: destination)
/// Task { for await fraction in operation.progress { model.progress = fraction } }
/// let video = try await operation.output
/// ```
///
/// Cancelling the task that awaits ``output``, or calling ``cancel()``, stops the work: it throws
/// ``MediaError/cancelled``, even when it fails another way on its way out, and leaves no partial file behind. The work
/// runs on its own from the moment the operation is made, so it can end before a cancel reaches it, even a cancel that
/// comes right after the operation is made; its result, a value or a failure, then stands.
///
/// The work is one piece shared by everything that awaits it, so cancelling any awaiting task stops it for all of
/// them: a view's task that ends when the view goes stops a transcode an outbox is waiting for too. When the result has
/// several readers that may stop waiting at different times, await ``output`` from one task that lives as long as the
/// work should, such as the outbox's, and hand the result to the others.
public struct MediaOperation<Output: Sendable>: Sendable {
    /// How far the work has got, from 0 to 1, each value larger than the last. Ends when the work ends, with 1 when it
    /// succeeded.
    ///
    /// The stream keeps only the latest value for a slow reader, and has one reader: iterate it from one place.
    public let progress: AsyncStream<Double>

    private let task: Task<Result<Output, MediaError>, Never>

    /// Starts `work`, which reports its progress to the reporter it's given.
    init(work: @escaping @Sendable (ProgressReporter) async throws(MediaError) -> Output) {
        let (stream, continuation) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        progress = stream
        let reporter = ProgressReporter(continuation)
        task = Task {
            defer { continuation.finish() }
            do throws(MediaError) {
                try MediaError.checkCancellation()
                let output = try await work(reporter)
                reporter.report(1)
                return .success(output)
            } catch {
                // Work stopped by a cancellation can fail in other ways on the way out; cancellation is the cause.
                return .failure(Task.isCancelled ? .cancelled : error)
            }
        }
    }

    /// The work's result, once it ends.
    ///
    /// Awaiting it from several places is fine: each gets the same result. Cancelling any task that awaits it cancels
    /// the work for every one of them, which then throw ``MediaError/cancelled`` unless the work had already ended.
    ///
    /// - Throws: The ``MediaError`` the work failed with, or ``MediaError/cancelled``.
    public var output: Output {
        get async throws(MediaError) {
            let task = task
            let result = await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                task.cancel()
            }
            return try result.get()
        }
    }

    /// Stops the work. Awaiting ``output`` then throws ``MediaError/cancelled``, unless the work had already finished,
    /// in which case its result stands.
    public func cancel() {
        task.cancel()
    }
}

/// Passes an operation's progress on to its stream: clamped to 0...1, only forward, and only in steps of a percent
/// or more, so a fast loop doesn't flood its reader.
final class ProgressReporter: Sendable {
    private let continuation: AsyncStream<Double>.Continuation
    private let lastReported = Mutex<Double>(-1)

    init(_ continuation: AsyncStream<Double>.Continuation) {
        self.continuation = continuation
    }

    /// Reports that `fraction` of the work is done.
    func report(_ fraction: Double) {
        guard fraction.isFinite else { return }
        let fraction = min(1, max(0, fraction))
        let shouldYield = lastReported.withLock { last in
            guard fraction > last, fraction - last >= 0.01 || fraction == 1 else { return false }
            last = fraction
            return true
        }
        if shouldYield { continuation.yield(fraction) }
    }
}
