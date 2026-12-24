import Foundation
import Testing
@testable import NamusKitUI

struct LinkDestinationTests {
    @Test("Only web links with a host make a destination", arguments: [
        "ftp://example.com/file",
        "mailto:someone@example.com",
        SamplePhoneNumber.link,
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
        ("https://bаnk.example/", "xn--bnk-6cd.example"),
        ("https://b%C3%BCcher.example/", "xn--bcher-kva.example"),
        ("https://bücher.example/", "xn--bcher-kva.example"),
        ("https://例え.テスト/", "xn--r8jz45g.xn--zckzah"),
        ("https://XN--BNK-6CD.example/", "xn--bnk-6cd.example")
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

    @Test("A host a browser reads as an IPv4 address shows as its dotted quad", arguments: [
        ("http://0x7f.1/", "127.0.0.1"),
        ("http://2130706433/", "127.0.0.1"),
        ("http://0177.0.0.1/", "127.0.0.1"),
        ("http://127.1/", "127.0.0.1"),
        ("http://192.168.1/", "192.168.0.1"),
        ("http://0XC0.0250.0x1.0x02/", "192.168.1.2"),
        ("http://3627734062/", "216.58.212.46"),
        ("http://1.2.3.4./", "1.2.3.4"),
        ("http://0x/", "0.0.0.0"),
        ("http://10.0.0.1/", "10.0.0.1")
    ])
    func ipv4(link: String, host: String) throws {
        let destination = try Self.destination(link)
        #expect(destination.host == host)
        #expect(destination.displayString == "http://\(host)/")
        #expect(!destination.hasPunycodeHost)
    }

    @Test("A host that ends in a number but spells no IPv4 address gives no destination", arguments: [
        "http://256.0.0.1/",
        "http://1.2.3.256/",
        "http://1.2.3.4.5/",
        "http://4294967296/",
        "http://0x100000000/",
        "http://09.0.0.1/",
        "http://example.123/"
    ])
    func notIPv4(link: String) throws {
        let url = try #require(URL(string: link))
        #expect(LinkDestination(url: url) == nil)
    }

    @Test("A name with digits in it stays a name", arguments: ["1.example", "example.0xg", "123abc"])
    func namesWithDigits(host: String) throws {
        #expect(try Self.destination("http://\(host)/").host == host)
    }

    @Test("The address shows percent-encoded, as plain ASCII, so no mark in it can reorder it", arguments: [
        "https://example.com/ü/\u{202E}fdp.exe?q=ü",
        "https://example.com/%C3%BC/%E2%80%AEfdp.exe?q=%C3%BC"
    ])
    func plainASCII(link: String) throws {
        let destination = try Self.destination(link)
        #expect(destination.displayString.unicodeScalars.allSatisfy { (0x21...0x7E).contains($0.value) })
        #expect(destination.displayString == "https://example.com/%C3%BC/%E2%80%AEfdp.exe?q=%C3%BC")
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

    @Test("The cut never splits an escape", arguments: ["%C3%BC", "ü"], 0..<6)
    func cutBetweenEscapes(character: String, padding: Int) throws {
        let path = String(repeating: "a", count: padding) + String(repeating: character, count: 300)
        let shown = try Self.destination("https://example.com/" + path).displayString
        #expect(shown.hasSuffix("…"))
        #expect((LinkDestination.displayLimit - 2)...LinkDestination.displayLimit ~= shown.count)
        #expect(Self.escapesAreWhole(shown.dropLast()))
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

    /// Whether every "%" in `text` starts a whole escape: two hexadecimal digits follow it.
    private static func escapesAreWhole(_ text: Substring) -> Bool {
        let characters = Array(text)
        return characters.indices.allSatisfy { index in
            guard characters[index] == "%" else { return true }
            return index + 2 < characters.count && characters[index + 1].isHexDigit && characters[index + 2].isHexDigit
        }
    }
}
