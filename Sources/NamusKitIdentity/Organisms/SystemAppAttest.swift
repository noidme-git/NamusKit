import DeviceCheck
import Foundation

/// The device's own App Attest service, DeviceCheck's `DCAppAttestService`.
///
/// It passes each call to the system's service as it is, and throws the `DCError` the service throws. Its keys stay
/// with the install: they don't move to another device, even one restored from a backup, and an app that's deleted
/// and installed again makes keys of its own.
///
/// Apps that use it need the App Attest entitlement (`com.apple.developer.devicecheck.appattest-environment`), set to
/// `development` or `production`.
public struct SystemAppAttest: AppAttestService {
    /// Creates the adapter over the device's App Attest service.
    public init() {}

    /// Whether this device can make and attest keys.
    public var isSupported: Bool {
        DCAppAttestService.shared.isSupported
    }

    /// Makes a key in the device's secure hardware and returns its ID.
    ///
    /// - Throws: The service's `DCError`.
    public func generateKey() async throws -> String {
        try await DCAppAttestService.shared.generateKey()
    }

    /// Asks Apple to attest the key named `keyID` over `clientDataHash`, and returns the attestation object.
    ///
    /// - Throws: The service's `DCError`, such as `serverUnavailable`, when trying again later with the same key may
    ///   work, or `invalidKey`.
    public func attestKey(_ keyID: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.attestKey(keyID, clientDataHash: clientDataHash)
    }

    /// Signs `clientDataHash` with the attested key named `keyID`, and returns the assertion object.
    ///
    /// - Throws: The service's `DCError`, such as `invalidKey` for a key this install doesn't hold.
    public func generateAssertion(_ keyID: String, clientDataHash: Data) async throws -> Data {
        try await DCAppAttestService.shared.generateAssertion(keyID, clientDataHash: clientDataHash)
    }
}
