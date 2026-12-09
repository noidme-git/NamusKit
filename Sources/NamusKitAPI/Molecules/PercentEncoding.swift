import Foundation

/// Percent-encoding for the parts of a request the kit builds from text: paths, query items and form fields. Each
/// encoder writes the characters it doesn't keep as `%XX` escapes of their UTF-8 bytes.
///
/// Values (a value in a path, a query item, a form field) keep only characters that mean the same thing to every
/// server. Literal path text, which code writes as the path's structure, also keeps the characters RFC 3986 allows
/// in a path, so its `/` separates segments and its `;`, `=` or `:` reach the server as written.
enum PercentEncoding {
    /// Literal path text: everything outside RFC 3986's `pchar` set and `/` is escaped, so `?`, `#` and `%` in the
    /// text stay text instead of starting a query, a fragment or an escape, while `/` still separates segments.
    static func pathLiteral(_ text: some StringProtocol) -> String {
        encode(text) { byte in
            isUnreserved(byte) || isSubDelimiter(byte) || ":@/".utf8.contains(byte)
        }
    }

    /// A value inside one path segment: only RFC 3986's unreserved characters stay, so a `/` can't start a segment,
    /// a `;` or `=` can't start a parameter, and a `+` is never read as a space.
    static func pathValue(_ text: some StringProtocol) -> String {
        encode(text, keeping: isUnreserved)
    }

    /// Query items joined with `&`, each as `name=value`, or as its bare name when it has no value.
    ///
    /// Only RFC 3986's unreserved characters stay, so a `+`, `&` or `=` in a name or value arrives as written: many
    /// servers read an unescaped `+` in a query as a space.
    static func query(_ items: [URLQueryItem]) -> String {
        items.map { item in
            let name = encode(item.name, keeping: isUnreserved)
            guard let value = item.value else { return name }
            return name + "=" + encode(value, keeping: isUnreserved)
        }
        .joined(separator: "&")
    }

    /// Form fields as the WHATWG URL Standard's `application/x-www-form-urlencoded` serializer writes them: a space
    /// becomes `+`, and only ASCII letters and digits and `*-._` stay. A field without a value gets an empty one.
    static func form(_ fields: [URLQueryItem]) -> String {
        fields.map { field in
            encodeFormComponent(field.name) + "=" + encodeFormComponent(field.value ?? "")
        }
        .joined(separator: "&")
    }

    private static func encodeFormComponent(_ text: String) -> String {
        encode(text, spaceAsPlus: true) { byte in
            isAlphanumeric(byte) || "*-._".utf8.contains(byte)
        }
    }

    private static func encode(
        _ text: some StringProtocol,
        spaceAsPlus: Bool = false,
        keeping isKept: (UInt8) -> Bool
    ) -> String {
        var encoded = ""
        encoded.reserveCapacity(text.utf8.count)
        for byte in text.utf8 {
            if isKept(byte) {
                encoded.unicodeScalars.append(Unicode.Scalar(byte))
            } else if spaceAsPlus, byte == UInt8(ascii: " ") {
                encoded.append("+")
            } else {
                encoded.append("%")
                encoded.append(hexDigits[Int(byte >> 4)])
                encoded.append(hexDigits[Int(byte & 0x0F)])
            }
        }
        return encoded
    }

    private static let hexDigits = Array("0123456789ABCDEF")

    private static func isAlphanumeric(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
            || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
            || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }

    /// RFC 3986's unreserved characters: ASCII letters and digits, and `-._~`.
    private static func isUnreserved(_ byte: UInt8) -> Bool {
        isAlphanumeric(byte) || "-._~".utf8.contains(byte)
    }

    /// RFC 3986's sub-delimiters: `!$&'()*+,;=`.
    private static func isSubDelimiter(_ byte: UInt8) -> Bool {
        "!$&'()*+,;=".utf8.contains(byte)
    }
}
