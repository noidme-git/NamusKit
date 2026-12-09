import Foundation
import Testing
@testable import NamusKitUI

struct LinkDestinationTests {
    @Test("Only web links with a host make a destination", arguments: [
        "ftp://example.com/file",
        "mailto:someone@example.com",
        "tel:+15555550100",
        "javascript:alert(1)",
        "file:///etc/hosts",
        "data:text/html,hello",
        "https:///no-host",
        "custom-scheme://example.com/"
    ])
    func refused(link: String) throws {
        let url = try #require(URL(string: link))
        #expect(LinkDestination(url: url) == nil)
    }

    @Test("A web link's host is in lower case, and so is its scheme when shown")
    func lowerCase() throws {
        let destination = try Self.destination("HTTPS://Example.COM/Path?Query=1#Part")
        #expect(destination.host == "example.com")
        #expect(destination.displayString == "https://example.com/Path?Query=1#Part")
        #expect(!destination.hasPunycodeHost)
        #expect(!destination.hasUserInfo)
    }

    @Test("A user name before an @ is never taken for the host, and isn't shown")
    func userInfo() throws {
        let destination = try Self.destination("https://bank.example@other.example/login")
        #expect(destination.host == "other.example")
        #expect(destination.hasUserInfo)
        #expect(destination.displayString == "https://other.example/login")

        let withPassword = try Self.destination("https://user:secret@example.com/")
        #expect(withPassword.hasUserInfo)
        #expect(withPassword.displayString == "https://example.com/")
    }

    @Test("A host in another alphabet reads in its xn-- form, and says so", arguments: [
        ("https://аpple.com/", "xn--pple-43d.com"),
        ("https://b%C3%BCcher.example/", "xn--bcher-kva.example"),
        ("https://bücher.example/", "xn--bcher-kva.example"),
        ("https://例え.テスト/", "xn--r8jz45g.xn--zckzah"),
        ("https://XN--PPLE-43D.com/", "xn--pple-43d.com")
    ])
    func punycode(link: String, host: String) throws {
        let destination = try Self.destination(link)
        #expect(destination.host == host)
        #expect(destination.hasPunycodeHost)
        #expect(destination.displayString == "https://\(host)/")
    }

    @Test("Letters written in another form reach the host a browser reaches")
    func mappedHost() throws {
        let fullWidthExample = "%EF%BD%85%EF%BD%98%EF%BD%81%EF%BD%8D%EF%BD%90%EF%BD%8C%EF%BD%85"
        let fullWidth = try Self.destination("https://\(fullWidthExample).com/")
        #expect(fullWidth.host == "example.com")
        #expect(!fullWidth.hasPunycodeHost)

        let escaped = try Self.destination("https://ex%41mple.com/")
        #expect(escaped.host == "example.com")
        #expect(escaped.displayString == "https://example.com/")
    }

    @Test("A host no browser could reach as written gives no destination", arguments: [
        "https://evil.example%2Fgood.example/",
        "https://a%E2%80%AEb.example/",
        "https://a%00b.example/",
        "https://a%20b.example/",
        "https://a..b.example/",
        "https://.example/"
    ])
    func unreachableHost(link: String) throws {
        let url = try #require(URL(string: link))
        #expect(LinkDestination(url: url) == nil)
    }

    @Test("A host may end in one dot")
    func trailingDot() throws {
        #expect(try Self.destination("https://example.com./").host == "example.com.")
    }

    @Test("An IPv6 host is kept without its brackets, and shown with them and its port")
    func ipv6() throws {
        let destination = try Self.destination("http://[2001:DB8::1]:8080/status")
        #expect(destination.host == "2001:db8::1")
        #expect(destination.displayString == "http://[2001:db8::1]:8080/status")
    }

    @Test("The address shows percent-encoded, as plain ASCII, so no mark in it can reorder it")
    func plainASCII() throws {
        let destination = try Self.destination("https://example.com/ü/%E2%80%AEfdp.exe?q=ü")
        #expect(destination.displayString.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) })
        #expect(destination.displayString.contains("%E2%80%AE"))
        #expect(!destination.displayString.unicodeScalars.contains("\u{202E}"))
    }

    @Test("The address shown stops at 200 characters, ending in an ellipsis")
    func cut() throws {
        let long = try Self.destination("https://example.com/" + String(repeating: "a", count: 400))
        #expect(long.displayString.count == LinkDestination.displayLimit)
        #expect(long.displayString.hasSuffix("…"))
        #expect(long.displayString.hasPrefix("https://example.com/aaa"))

        let exact = "https://example.com/" + String(repeating: "b", count: LinkDestination.displayLimit - 20)
        #expect(try Self.destination(exact).displayString == exact)
    }

    @Test("The link to open is the one given")
    func keepsURL() throws {
        let url = try #require(URL(string: "https://bank.example@other.example/login"))
        #expect(LinkDestination(url: url)?.url == url)
    }

    private static func destination(_ link: String) throws -> LinkDestination {
        let url = try #require(URL(string: link))
        return try #require(LinkDestination(url: url))
    }
}
