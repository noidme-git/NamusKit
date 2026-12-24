import DeviceCheck
import Foundation
import Testing
@testable import NamusKitIdentity

/// How the system's App Attest errors become the port's. DeviceCheck's service can't run in tests, so what's tested
/// is the mapping, from errors built as DeviceCheck throws them.
struct SystemAppAttestTests {
    @Test func theTwoErrorsAppleGivesRulesForMapToTheirOwnCases() {
        #expect(AppAttestError(DCError(.invalidKey)) == .invalidKey)
        #expect(AppAttestError(DCError(.serverUnavailable)) == .serverUnavailable)
    }

    @Test(arguments: [DCError.Code.unknownSystemFailure, .featureUnsupported, .invalidInput])
    func everyOtherDeviceCheckErrorKeepsItsCode(code: DCError.Code) {
        #expect(AppAttestError(DCError(code)) == .failed(code: code.rawValue))
    }

    @Test func anErrorFromElsewhereKeepsItsCode() {
        #expect(AppAttestError(NSError(domain: "SomeDomain", code: 7)) == .failed(code: 7))
    }
}
