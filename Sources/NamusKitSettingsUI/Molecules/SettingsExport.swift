import Foundation
import NamusKitCore

/// The settings a person can carry to another device or keep as a backup, as JSON:
/// `{"format":1,"values":{"appearance.theme":"dark","privacy.read-receipts":true}}`.
///
/// It's a plain object of keys and values, sorted by key, so it reads well and compares line by line. Values that
/// can't be read, such as a `null` or an object, are kept as missing, for the importer to count, rather than failing
/// the whole export.
struct SettingsExport: Sendable, Equatable {
    /// The format this version writes, and the newest it reads.
    static let currentFormat = 1
    /// The largest export read: far more than any app's settings, and small enough that a stray large file is turned
    /// away before it's parsed.
    static let maximumSize = 1 << 20

    /// Each value by its key; nil for a value that couldn't be read.
    var values: [String: SettingValue?]

    /// Creates an export of `values`.
    init(values: [SettingKey: SettingValue]) {
        self.values = Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) })
    }

    /// Reads an export.
    ///
    /// - Throws: ``SettingsError/unreadableExport`` when the data is too large or isn't an export, and
    ///   ``SettingsError/unsupportedFormat`` when a newer version of the kit made it.
    init(decoding data: Data) throws(SettingsError) {
        guard data.count <= Self.maximumSize else { throw .unreadableExport }
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw .unreadableExport }
        guard header.format <= Self.currentFormat else { throw .unsupportedFormat }
        guard header.format >= 1, let body = try? decoder.decode(Body.self, from: data) else {
            throw .unreadableExport
        }
        values = body.values.mapValues(\.value)
    }

    /// The export as JSON, keys sorted.
    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let body = EncodedBody(format: Self.currentFormat, values: values.compactMapValues(\.self))
        // A dictionary of strings and plain values always encodes.
        return (try? encoder.encode(body)) ?? Data()
    }

    /// The part read first, to turn away a format this version can't read before reading the rest.
    private struct Header: Decodable {
        let format: Int
    }

    /// The whole export, each value read on its own.
    private struct Body: Decodable {
        let values: [String: LenientValue]
    }

    /// The whole export as written.
    private struct EncodedBody: Encodable {
        let format: Int
        let values: [String: SettingValue]
    }

    /// A value, or nil when it isn't one a setting can hold.
    private struct LenientValue: Decodable {
        let value: SettingValue?

        init(from decoder: any Decoder) throws {
            value = try? SettingValue(from: decoder)
        }
    }
}
