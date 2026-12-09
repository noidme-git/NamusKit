import Foundation
@testable import NamusKitTor
import Testing

/// Session configurations made on a route: every connection through the proxy, nothing kept between requests.
struct SessionConfigurationTests {
    @Test func everyConnectionGoesThroughTheProxyWithNoFailover() throws {
        let configuration = testRoute.makeSessionConfiguration()
        let proxy = try #require(configuration.proxyConfigurations.first)
        #expect(configuration.proxyConfigurations.count == 1)
        #expect(!proxy.allowFailover)
        #expect(proxy.matchDomains.isEmpty)
        #expect(proxy.excludedDomains.isEmpty)
        #expect(configuration.connectionProxyDictionary == nil)
    }

    @Test func nothingLinksOneRequestToAnother() {
        let configuration = testRoute.makeSessionConfiguration()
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

        let configuration = testRoute.makeSessionConfiguration(from: base)

        #expect(configuration.httpAdditionalHeaders?["Accept"] as? String == "application/json")
        #expect(configuration.timeoutIntervalForRequest == 17)
        #expect(configuration.connectionProxyDictionary == nil)
        #expect(base.proxyConfigurations.isEmpty)
        #expect(base.connectionProxyDictionary?["HTTPEnable"] as? Int == 1)
    }

    @Test func anIsolationKeyKeepsASingleProxyWithNoFailover() throws {
        let configuration = testRoute.makeSessionConfiguration(isolationKey: "account-1")
        let proxy = try #require(configuration.proxyConfigurations.first)
        #expect(configuration.proxyConfigurations.count == 1)
        #expect(!proxy.allowFailover)
    }
}
