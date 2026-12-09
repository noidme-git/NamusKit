/// An error that writes more in a log than its type and case, such as a status code, and nothing that can carry
/// secrets or personal data.
///
/// A message's `\(error)` writes a Swift error as its type and case, such as `UploadError.rejected`, and leaves out its
/// payload, which can carry names, paths or message text. When the payload holds details that are safe and help
/// diagnose a failure, such as an HTTP status or a system error code, the error's type can write them:
///
/// ```swift
/// extension UploadError: LoggableError {
///     var logDescription: String {
///         switch self {
///         case .rejected(let status, _): "UploadError.rejected \(status)"
///         case .offline: "UploadError.offline"
///         }
///     }
/// }
/// ```
public protocol LoggableError: Error {
    /// What a log writes for this error: its type and case, then only details that are safe for anyone to read, such as
    /// a status code. Never a description, a path, a name or message text.
    var logDescription: String { get }
}
