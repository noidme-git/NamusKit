import Foundation
@testable import NamusKitTor
import Network
import Synchronization
import Testing

/// Session configurations made on a proxy: every connection through it, nothing kept between requests.
struct SessionConfigurationTests {
    @Test func everyConnectionGoesThroughTheProxyWithNoFailover() throws {
        let configuration = testProxy.makeSessionConfiguration()
        let proxy = try #require(configuration.proxyConfigurations.first)
        #expect(configuration.proxyConfigurations.count == 1)
        #expect(!proxy.allowFailover)
        #expect(proxy.matchDomains.isEmpty)
        #expect(proxy.excludedDomains.isEmpty)
        #expect(configuration.connectionProxyDictionary == nil)
    }

    @Test func nothingLinksOneRequestToAnother() {
        let configuration = testProxy.makeSessionConfiguration()
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.urlCache == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func theBaseKeepsItsSettingsAndIsntChanged() {
        let base = URLSessionConfiguration.ephemeral
        base.httpAdditionalHeaders = ["Accept": "application/json"]
        base.timeoutIntervalForRequest = 17
        base.connectionProxyDictionary = ["HTTPEnable": 1]

        let configuration = testProxy.makeSessionConfiguration(from: base)

        #expect(configuration.httpAdditionalHeaders?["Accept"] as? String == "application/json")
        #expect(configuration.timeoutIntervalForRequest == 17)
        #expect(configuration.connectionProxyDictionary == nil)
        #expect(base.proxyConfigurations.isEmpty)
        #expect(base.connectionProxyDictionary?["HTTPEnable"] as? Int == 1)
    }

    @Test func anIsolationKeyBecomesTheProxysCredential() throws {
        let credentials = Mutex<[String]>([])
        let configuration = testProxy.makeSessionConfiguration(
            from: .ephemeral,
            isolationKey: "account-1"
        ) { _, username, password in
            credentials.withLock { $0.append("\(username):\(password)") }
        }
        #expect(credentials.withLock { $0 } == ["account-1:account-1"])
        let proxy = try #require(configuration.proxyConfigurations.first)
        #expect(configuration.proxyConfigurations.count == 1)
        #expect(!proxy.allowFailover)
    }

    @Test func withoutAnIsolationKeyTheProxyHasNoCredential() {
        let calls = Mutex(0)
        _ = testProxy.makeSessionConfiguration(from: .ephemeral, isolationKey: nil) { _, _, _ in
            calls.withLock { $0 += 1 }
        }
        #expect(calls.withLock { $0 } == 0)
    }
}
