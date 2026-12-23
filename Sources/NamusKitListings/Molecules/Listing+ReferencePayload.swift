import Foundation
import NamusKitWire

extension Listing.Reference {
    /// The version of the payload ``payload()`` writes. A typed part of a message carries it as the part's version,
    /// the payload's only one.
    public static let payloadVersion = 1

    /// The most bytes a payload holds.
    static let maximumPayloadByteCount = 1_024
    /// The most bytes of a title, an identifier, a cover's address and an amount.
    static let maximumTitleByteCount = 256
    static let maximumIdentifierByteCount = 128
    static let maximumCoverByteCount = 512
    static let maximumAmountByteCount = 64

    /// The payload's tags.
    private enum Tag {
        static let id: UInt64 = 1
        static let title: UInt64 = 2
        static let amount: UInt64 = 3
        static let upperAmount: UInt64 = 4
        static let currency: UInt64 = 5
        static let period: UInt64 = 6
        static let cover: UInt64 = 7
        static let negotiable: UInt64 = 8
        /// The tags of a price, each with its amount.
        static let price = [amount, upperAmount, currency, period, negotiable]
    }

    /// The reference as bytes, for a typed part of a message, in version ``payloadVersion``: at most 1 KiB of TLV
    /// records, with its title cut to 256 bytes on a character's edge and a cover kept only as an https address with
    /// a host, of at most 512 bytes.
    ///
    /// The records are, by tag: 1 the identifier, 2 the title, 3 the amount, 4 the upper amount, 5 the currency, 6
    /// the period, 7 the cover's address, and 8 a 1 when the price is negotiable. Amounts are plain digits with at
    /// most one point between them, the currency three letters A to Z.
    ///
    /// - Throws: ``ListingsError/malformed`` when the price can't be written so, such as a negative amount or a
    ///   currency that isn't three letters, or the payload would be over 1 KiB.
    public func payload() throws(ListingsError) -> Data {
        var writer = TLVFieldWriter()
        writer.append(Tag.id, id.rawValue)
        writer.append(Tag.title, Self.cut(title, toByteCount: Self.maximumTitleByteCount))
        if let pricing {
            writer.append(Tag.amount, try Self.text(of: pricing.amount))
            if let upperAmount = pricing.upperAmount {
                writer.append(Tag.upperAmount, try Self.text(of: upperAmount))
            }
            guard Self.isCurrencyCode(pricing.currencyCode) else { throw .malformed }
            writer.append(Tag.currency, pricing.currencyCode)
            if let period = pricing.period {
                writer.append(Tag.period, period.rawValue)
            }
        }
        if let coverURL, Self.isCoverAddress(coverURL) {
            writer.append(Tag.cover, coverURL.absoluteString)
        }
        if pricing?.isNegotiable == true {
            writer.append(Tag.negotiable, varints: 1)
        }
        let payload = writer.encoded()
        guard payload.count <= Self.maximumPayloadByteCount else { throw .malformed }
        return payload
    }

    /// Reads a reference from a typed part's payload of version `version`.
    ///
    /// A tag it doesn't know is skipped, so a later version can add fields.
    ///
    /// - Parameters:
    ///   - payload: The part's payload.
    ///   - version: The part's version.
    /// - Throws: ``ListingsError/unsupported`` for a version other than ``payloadVersion``, and
    ///   ``ListingsError/malformed`` for a payload over 1 KiB, a field over its limit or written twice, one that
    ///   isn't what it holds, or no identifier.
    public init(payload: some DataProtocol, version: Int) throws(ListingsError) {
        guard version == Self.payloadVersion else { throw .unsupported }
        guard payload.count <= Self.maximumPayloadByteCount else { throw .malformed }
        let fields = try TLVFields(decoding: payload, repeats: .never, malformed: ListingsError.malformed)
        guard let idText = try fields.string(Tag.id, maximumByteCount: Self.maximumIdentifierByteCount),
              let id = Listing.ID(rawValue: idText)
        else { throw .malformed }
        let title = try fields.string(Tag.title, maximumByteCount: Self.maximumTitleByteCount) ?? ""
        var coverURL: URL?
        if let text = try fields.string(Tag.cover, maximumByteCount: Self.maximumCoverByteCount) {
            guard let url = URL(string: text), Self.isCoverAddress(url) else { throw .malformed }
            coverURL = url
        }
        self.init(id: id, title: title, pricing: try Self.pricing(in: fields), coverURL: coverURL)
    }

    /// The price the fields hold; nil when they hold none.
    private static func pricing(in fields: TLVFields<ListingsError>) throws(ListingsError) -> Listing.Pricing? {
        guard let amountText = try fields.string(Tag.amount, maximumByteCount: maximumAmountByteCount) else {
            guard Tag.price.allSatisfy({ fields.contains($0) == false }) else { throw .malformed }
            return nil
        }
        var upperAmount: Decimal?
        if let text = try fields.string(Tag.upperAmount, maximumByteCount: maximumAmountByteCount) {
            upperAmount = try amount(text)
        }
        guard let currencyCode = try fields.string(Tag.currency), isCurrencyCode(currencyCode) else {
            throw .malformed
        }
        var period: Listing.Pricing.Period?
        if let text = try fields.string(Tag.period) {
            guard let known = Listing.Pricing.Period(rawValue: text) else { throw .malformed }
            period = known
        }
        let negotiable = try fields.varint(Tag.negotiable)
        guard negotiable == nil || negotiable == 1 else { throw .malformed }
        return Listing.Pricing(
            amount: try amount(amountText),
            upperAmount: upperAmount,
            currencyCode: currencyCode,
            period: period,
            isNegotiable: negotiable == 1
        )
    }

    /// `amount` as plain digits with at most one point between them.
    ///
    /// - Throws: ``ListingsError/malformed`` for an amount that can't be written so, such as a negative one or NaN.
    private static func text(of amount: Decimal) throws(ListingsError) -> String {
        let text = amount.description
        guard isPlainAmount(text) else { throw .malformed }
        return text
    }

    /// The amount `text` writes.
    ///
    /// - Throws: ``ListingsError/malformed`` unless it's plain digits with at most one point between them.
    private static func amount(_ text: String) throws(ListingsError) -> Decimal {
        guard isPlainAmount(text), let amount = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              amount.isNaN == false
        else { throw .malformed }
        return amount
    }

    /// Whether `text` is digits 0 to 9, with at most one point between two of them, and no longer than an amount may
    /// be.
    private static func isPlainAmount(_ text: String) -> Bool {
        let parts = text.utf8.split(separator: UInt8(ascii: "."), maxSplits: 1, omittingEmptySubsequences: false)
        return text.utf8.count <= maximumAmountByteCount && parts.allSatisfy { part in
            part.isEmpty == false && part.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
        }
    }

    /// Whether `url` is a cover's address a payload holds: https, with a host, and at most 512 bytes. The writer leaves
    /// out any other cover, and the reader refuses one.
    private static func isCoverAddress(_ url: URL) -> Bool {
        url.scheme == "https" && url.host()?.isEmpty == false
            && url.absoluteString.utf8.count <= maximumCoverByteCount
    }

    /// Whether `code` is three letters A to Z, as an ISO 4217 currency code is.
    private static func isCurrencyCode(_ code: String) -> Bool {
        code.utf8.count == 3 && code.utf8.allSatisfy { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) }
    }

    /// `text`, cut to at most `limit` bytes of UTF-8 on a character's edge.
    private static func cut(_ text: String, toByteCount limit: Int) -> String {
        var byteCount = 0
        var end = text.startIndex
        while end < text.endIndex {
            let next = text.index(after: end)
            byteCount += text.utf8.distance(from: end, to: next)
            guard byteCount <= limit else { break }
            end = next
        }
        return String(text[..<end])
    }
}
