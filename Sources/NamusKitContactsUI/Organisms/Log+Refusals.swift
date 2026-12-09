import NamusKitCore
import NamusKitIdentity

extension Log {
    /// Writes why `action` on `person` didn't happen: at warning when the screen or the store turned it down, at
    /// error when it failed. The error is written as its type and case, never its description.
    ///
    /// - Returns: What to tell the person.
    func failure(of action: PersonAction, on person: Fingerprint, _ error: any Error) -> ContactsUIError {
        let reason = ContactsUIError(error)
        let level: LogLevel = reason.isRefusal ? .warning : .error
        write("Couldn't \(public: action.rawValue) \(redacted: person): \(error)", at: level)
        return reason
    }
}
