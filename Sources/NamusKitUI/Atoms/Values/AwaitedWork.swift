/// What the kit's views make of the app's async work they await from a task, such as checking a code, trying a load
/// again, or loading an image: whether it ended because the view stopped waiting for it.
///
/// The one owner of that rule, so a view that goes away mid-check, or a row that scrolls off mid-load, never writes a
/// failure or announces one, whatever the work makes of being cancelled.
enum AwaitedWork {
    /// Whether `error` ended the work because the task awaiting it was cancelled, as when the view went away or asked
    /// for other work: `CancellationError`, or any error thrown once the task is cancelled, such as a URL session's
    /// `URLError.cancelled`. Such an ending is never a failure: there's no one to tell. Read it where the error is
    /// caught, in the task that awaited the work.
    static func wasCancelled(_ error: any Error) -> Bool {
        error is CancellationError || Task.isCancelled
    }
}
