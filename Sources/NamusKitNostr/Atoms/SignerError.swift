/// Why a ``NostrSigner`` didn't sign, seal or open what it was asked to.
///
/// A signer that keeps its key elsewhere, such as a signer app or a remote signer that asks the person first, fails in
/// ways a key in memory never does: the person says no, the signer can't be reached, or it answers late or wrongly.
/// The cases say which, so a caller can tell the person what happened, or try again later. They carry no keys, text
/// or payloads, so logging one shows only what went wrong.
public enum SignerError: Error, Sendable, Hashable {
    /// The signer, or the person it asked, said no.
    case refused

    /// The signer can't be reached now, as when its app isn't installed or its connection is down. Nothing was signed.
    case unavailable

    /// The signer didn't answer in time.
    case timedOut

    /// The signer answered with something other than what it was asked for, such as an event other than the one it
    /// was asked to sign, or one signed by another key: the answer can't be trusted, so it isn't used.
    case invalidAnswer

    /// What the signer was asked, or what it opened, breaks a rule of the protocol, and the ``NostrError`` says which:
    /// an event whose author isn't the signer's key, text too long to seal, or a payload that doesn't open.
    case malformed(NostrError)

    /// The task that asked was cancelled before the signer answered.
    case cancelled

    /// What `body` returns, with a ``NostrError`` it throws given as ``malformed(_:)``: the one place a signer's
    /// protocol errors become this type, for this package's signers and their test doubles.
    package static func malformedIfThrows<Value>(_ body: () throws(NostrError) -> Value) throws(SignerError) -> Value {
        do throws(NostrError) {
            return try body()
        } catch {
            throw .malformed(error)
        }
    }
}
