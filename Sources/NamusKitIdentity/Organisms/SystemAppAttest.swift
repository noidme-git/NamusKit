import DeviceCheck
import Foundation

/// The device's own App Attest service, DeviceCheck's `DCAppAttestService`.
///
/// It passes each call to the system's service as it is, and throws what failed as an ``AppAttestError``: DeviceCheck's
/// `invalidKey` and `serverUnavailable` as the cases of the same names, and any other error by its code. Its keys stay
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
    public func generateKey() async throws(AppAttestError) -> String {
        do {
            return try await DCAppAttestService.shared.generateKey()
        } catch {
            throw AppAttestError(error)
        }
    }

    /// Asks Apple to attest the key named `keyID` over `clientDataHash`, and returns the attestation object.
    public func attestKey(_ keyID: String, clientDataHash: Data) async throws(AppAttestError) -> Data {
        do {
            return try await DCAppAttestService.shared.attestKey(keyID, clientDataHash: clientDataHash)
        } catch {
            throw AppAttestError(error)
        }
    }

    /// Signs `clientDataHash` with the attested key named `keyID`, and returns the assertion object.
    public func generateAssertion(_ keyID: String, clientDataHash: Data) async throws(AppAttestError) -> Data {
        do {
            return try await DCAppAttestService.shared.generateAssertion(keyID, clientDataHash: clientDataHash)
        } catch {
            throw AppAttestError(error)
        }
    }
}

extension AppAttestError {
    /// What DeviceCheck threw, in this kit's terms: `invalidKey` and `serverUnavailable` as the cases of the same
    /// names, and any other error by its code.
    init(_ error: any Error) {
        switch (error as? DCError)?.code {
        case .invalidKey?: self = .invalidKey
        case .serverUnavailable?: self = .serverUnavailable
        default: self = .failed(code: (error as NSError).code)
        }
    }
}
