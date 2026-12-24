import NamusKitCore

/// Why a device's App Attest service failed, in the terms its rules for keys depend on.
///
/// An ``AppAttestService`` throws only these, and an ``InstallAttestation`` applies the rules: it makes and attests a
/// new key when the old one is ``invalidKey``, keeps the key to try again later when the server is
/// ``serverUnavailable``, and forgets a key whose attestation ``failed(code:)``.
public enum AppAttestError: Error, Sendable, Hashable {
    /// The key can't be used, and never will be: the service doesn't hold it, as after the app was deleted and
    /// installed again, or it was attested already, or it isn't attested yet and was asked to sign, or Apple rejected
    /// it.
    case invalidKey
    /// The service couldn't reach Apple to attest the key. Trying again later, with the same key and client data, may
    /// work.
    case serverUnavailable
    /// The service failed in another way, with the code it gave: one of DeviceCheck's, such as 0 for a failure of the
    /// system, 1 where the device or an app extension can't attest, and 2 for input it can't read.
    case failed(code: Int)
}

extension AppAttestError: LoggableError {
    /// The case and, for ``failed(code:)``, the service's code, such as `AppAttestError.failed 0`.
    public var logDescription: String {
        switch self {
        case .invalidKey: "AppAttestError.invalidKey"
        case .serverUnavailable: "AppAttestError.serverUnavailable"
        case .failed(let code): "AppAttestError.failed \(code)"
        }
    }
}
