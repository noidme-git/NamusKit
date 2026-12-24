import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitNotifications

/// The push pass values: the classes an app names, the pass a holder keeps, the audience a pass is made for, and the
/// policy that times making and renewing them.
@Suite("Push pass values", .timeLimit(.minutes(1)))
struct PushPassValueTests {
    /// Classes as an app names them: the kit names none of its own.
    static let calls = PushClasses(rawValue: 1)
    static let alerts = PushClasses(rawValue: 2)
    static let messages = PushClasses(rawValue: 16)

    // MARK: Classes

    @Test func classesAreTheBitsAnAppNamesAndTravelAsTheirByte() throws {
        let classes: PushClasses = [Self.calls, Self.messages]

        #expect(classes.rawValue == 17)
        #expect(classes.contains(Self.messages))
        #expect(!classes.contains(Self.alerts))
        #expect(String(data: try JSONEncoder().encode(classes), encoding: .utf8) == "17")
        #expect(try JSONDecoder().decode(PushClasses.self, from: Data("17".utf8)) == classes)
    }

    // MARK: Audiences

    @Test func eachAudienceIsMadeAtRandom() {
        let audiences = Set((0..<64).map { _ in PassAudience() })

        #expect(audiences.count == 64)
        #expect(audiences.allSatisfy { $0.bytes.count == 8 })
    }

    @Test func anAudienceTravelsAsItsEightBytesInBase64URL() throws {
        let audience = try #require(PassAudience(bytes: Data(0..<8)))

        let json = try JSONEncoder().encode(audience)

        #expect(String(data: json, encoding: .utf8) == #""AAECAwQFBgc""#)
        #expect(try JSONDecoder().decode(PassAudience.self, from: json) == audience)
    }

    @Test(arguments: [#""AAECAwQFBg""#, #""AAECAwQFBgcI""#, #""AAECAwQFBgc=""#, #""AAECAwQF+gc""#, "7"])
    func anAudienceOfAnyOtherFormDoesntDecode(json: String) {
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PassAudience.self, from: Data(json.utf8))
        }
    }

    @Test func anAudienceIsMadeOnlyFromEightBytes() {
        #expect(PassAudience(bytes: Data(0..<7)) == nil)
        #expect(PassAudience(bytes: Data(0..<9)) == nil)
    }

    @Test func everyoneIsAnAudienceOfItsOwnThatNoNewAudienceIs() throws {
        let json = try JSONEncoder().encode(PassAudience.everyone)

        #expect(String(data: json, encoding: .utf8) == #""AAAAAAAAAAA""#)
        #expect(try JSONDecoder().decode(PassAudience.self, from: json) == .everyone)
        #expect((0..<64).allSatisfy { _ in PassAudience() != .everyone })
    }

    // MARK: Passes

    @Test func aPassRoundTripsThroughCodable() throws {
        let pass = PushPass(
            sealed: Data(repeating: 0xA5, count: 305),
            classes: [Self.calls, Self.alerts],
            softEndDate: Date(timeIntervalSince1970: 1_774_771_200)
        )

        let decoded = try JSONDecoder().decode(PushPass.self, from: JSONEncoder().encode(pass))

        #expect(decoded == pass)
        #expect(decoded.sealed.count == 305)
        #expect(decoded.classes == [Self.calls, Self.alerts])
    }

    // MARK: Policy

    @Test func thePolicysDefaultsAreTheRelaysTimings() {
        let policy = PassPolicy()
        let day: Int64 = 86_400

        #expect(policy.softLife == .seconds(90 * day))
        #expect(policy.passLife == .seconds(400 * day))
        #expect(policy.renewAfter == .seconds(40 * day))
        #expect(policy.renewJitter == .seconds(10 * day))
        #expect(policy.lineLife == .seconds(399 * day))
        #expect(policy.resendBeforeLapse == .seconds(60 * day))
        #expect(policy.requestSpacing == .seconds(5))
        #expect(policy.linesPerRequest == 64)
        #expect(policy.freshStartCheckInterval == .seconds(day))
    }

    // MARK: The app's ID on its relay

    @Test func aRelayConfigurationNamesTheAppByAPlainNameOrNotAtAll() throws {
        let key = PushServerKey(id: 1, key: PrivateAgreementKey().publicKey)
        let longest = "a" + String(repeating: "b.c_d-9", count: 9)

        let named = PushRelayConfiguration(
            endpoint: URL(filePath: "/push"),
            serverKeys: [key],
            labels: .example,
            appID: longest
        )
        let unnamed = PushRelayConfiguration(endpoint: URL(filePath: "/push"), serverKeys: [key], labels: .example)

        #expect(longest.utf8.count == 64)
        #expect(named.appID == longest)
        #expect(unnamed.appID == nil)
    }

    #if os(macOS)
    @Test("An app ID that isn't a plain name stops the process", arguments: ["", "Example", "9lives", "a b", "é"])
    func anAppIDThatIsntAPlainNameStopsTheProcess(appID: String) async {
        await #expect(processExitsWith: .failure) { [appID] in
            _ = PushRelayConfiguration(
                endpoint: URL(filePath: "/push"),
                serverKeys: [PushServerKey(id: 1, key: PrivateAgreementKey().publicKey)],
                labels: .example,
                appID: appID
            )
        }
    }

    @Test("An app ID longer than 64 bytes stops the process")
    func anAppIDLongerThan64BytesStopsTheProcess() async {
        await #expect(processExitsWith: .failure) {
            _ = PushRelayConfiguration(
                endpoint: URL(filePath: "/push"),
                serverKeys: [PushServerKey(id: 1, key: PrivateAgreementKey().publicKey)],
                labels: .example,
                appID: String(repeating: "a", count: 65)
            )
        }
    }
    #endif

    @Test func aPolicyTakesAnAppsOwnTimings() {
        var policy = PassPolicy(softLife: .seconds(30 * 86_400), linesPerRequest: 16)
        policy.requestSpacing = .seconds(12)

        #expect(policy.softLife == .seconds(30 * 86_400))
        #expect(policy.renewAfter == .seconds(40 * 86_400))
        #expect(policy.requestSpacing == .seconds(12))
        #expect(policy.linesPerRequest == 16)
        #expect(policy != PassPolicy())
    }
}
