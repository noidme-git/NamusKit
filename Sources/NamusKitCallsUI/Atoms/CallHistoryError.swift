/// Why a ``CallHistoryModel`` couldn't read its history.
///
/// What the app's file store throws, such as NamusKitCore's `CoreError.deviceLocked` while the device is locked,
/// reaches ``CallHistoryFailure`` as it is; these are the model's own reasons. While the file can't be read, the model
/// keeps the calls that end in memory and never writes over the file, until ``CallHistoryModel/removeAll()`` removes
/// it.
public enum CallHistoryError: Error, Sendable, Hashable {
    /// The history's file isn't a history this kit wrote: it's damaged. A file that is one, but holds a call this
    /// version can't read, isn't: that call is left out.
    case malformedStoredData
    /// A newer version of the kit wrote the history's file, in a form this one can't read.
    case unsupportedVersion
}
