import Foundation

/// A device's App Attest service: it makes keys in the device's secure hardware, has Apple attest that a key belongs
/// to a real install of the app, and signs assertions with an attested key.
///
/// ``SystemAppAttest`` is the device's own service. An ``InstallAttestation`` takes one, so tests give it a scripted
/// stand-in, such as NamusKitTesting's `FakeAppAttest`.
///
/// Each method answers as the device's service does, and throws what failed as an ``AppAttestError``, so no caller
/// needs DeviceCheck's own errors. An implementation adds nothing of its own: an ``InstallAttestation`` decides what
/// to make, attest and assert, and what each error means for the key.
public protocol AppAttestService: Sendable {
    /// Whether this device can make and attest keys. A simulator, a Mac and some older devices can't.
    var isSupported: Bool { get }

    /// Makes a key in the device's secure hardware.
    ///
    /// - Returns: The key's ID, which names it in the other calls.
    func generateKey() async throws(AppAttestError) -> String

    /// Asks Apple to attest the key named `keyID`, over `clientDataHash`. A key is attested once:
    /// ``AppAttestError/invalidKey`` for one attested already.
    ///
    /// - Parameters:
    ///   - keyID: A key ``generateKey()`` made on this device.
    ///   - clientDataHash: The SHA-256 of the client data the attestation is over.
    /// - Returns: The attestation object, for a server to check with Apple's root certificate.
    func attestKey(_ keyID: String, clientDataHash: Data) async throws(AppAttestError) -> Data

    /// Signs `clientDataHash` with the attested key named `keyID`.
    ///
    /// - Parameters:
    ///   - keyID: A key this device made and Apple attested.
    ///   - clientDataHash: The SHA-256 of the client data the assertion is over.
    /// - Returns: The assertion object, for a server that knows the key to check.
    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws(AppAttestError) -> Data
}
