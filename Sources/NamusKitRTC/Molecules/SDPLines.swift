import Foundation

/// A session description's text as lines, for the few changes the kit makes to it: format parameters, attributes,
/// codec order and candidate lines. It keeps the line separator it found, CRLF as SDP has it or a bare LF.
struct SDPLines {
    var lines: [String]
    let separator: String

    init(_ sdp: String) {
        separator = sdp.contains("\r\n") ? "\r\n" : "\n"
        lines = sdp.components(separatedBy: separator)
    }

    var text: String {
        lines.joined(separator: separator)
    }

    /// The lines of the first `media` section: its `m=` line up to the next `m=` line or the end.
    func section(_ media: String) -> Range<Int>? {
        guard let start = lines.firstIndex(where: { $0.hasPrefix("m=\(media) ") }) else { return nil }
        let end = lines[(start + 1)...].firstIndex { $0.hasPrefix("m=") } ?? lines.endIndex
        return start..<end
    }

    /// The payload types `a=rtpmap` gives `codec` (such as "opus"), in `range` or everywhere, in order.
    func payloadTypes(_ codec: String, in range: Range<Int>? = nil) -> [String] {
        lines[range ?? lines.indices].compactMap { line -> String? in
            guard line.hasPrefix("a=rtpmap:"), line.lowercased().contains(" \(codec)/") else { return nil }
            return String(line.dropFirst("a=rtpmap:".count).prefix { $0 != " " })
        }
    }

    /// The payload types an `m=` line lists, in its order.
    func listedTypes(at index: Int) -> [String] {
        lines[index].split(separator: " ").dropFirst(3).map(String.init)
    }

    /// Sets the `m=` line at `index` to list `types`, keeping its first three fields.
    mutating func setListedTypes(_ types: [String], at index: Int) {
        let fields = lines[index].split(separator: " ").map(String.init)
        guard fields.count > 3 else { return }
        lines[index] = (Array(fields.prefix(3)) + types).joined(separator: " ")
    }

    /// The whole-number value of `a=name:` in the section at `range`, or nil when it has none or it isn't a number.
    func attribute(_ name: String, in range: Range<Int>) -> Int? {
        let prefix = "a=\(name):"
        return lines[range].first { $0.hasPrefix(prefix) }.flatMap { Int($0.dropFirst(prefix.count)) }
    }

    /// Sets `a=name:value` in the section at `range` to what `value` makes of the one there (nil when there's none),
    /// adding it at the section's end, before any blank last line.
    mutating func setAttribute(_ name: String, in range: Range<Int>, value: (Int?) -> Int) {
        let prefix = "a=\(name):"
        if let index = lines[range].firstIndex(where: { $0.hasPrefix(prefix) }) {
            lines[index] = prefix + String(value(Int(lines[index].dropFirst(prefix.count))))
        } else {
            var end = range.upperBound
            while end > range.lowerBound + 1, lines[end - 1].isEmpty {
                end -= 1
            }
            lines.insert(prefix + String(value(nil)), at: end)
        }
    }

    /// The parameters of the format line of payload `type`: `a=fmtp:111 minptime=10;useinbandfec=1` gives
    /// `["minptime=10", "useinbandfec=1"]`; nil when it has none.
    func formatParameters(of type: String) -> [String]? {
        let prefix = "a=fmtp:\(type) "
        guard let line = lines.first(where: { $0.hasPrefix(prefix) }) else { return nil }
        return line.dropFirst(prefix.count).split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// Sets the format line of payload `type` to `parameters`, adding it after its `a=rtpmap` line when it has none.
    mutating func setFormatParameters(_ parameters: [String], of type: String) {
        let prefix = "a=fmtp:\(type) "
        let line = prefix + parameters.joined(separator: ";")
        if let index = lines.firstIndex(where: { $0.hasPrefix(prefix) }) {
            lines[index] = line
        } else if let rtpmap = lines.firstIndex(where: { $0.hasPrefix("a=rtpmap:\(type) ") }) {
            lines.insert(line, at: rtpmap + 1)
        }
    }

    /// The ICE username fragment (`a=ice-ufrag`) the description names first, at its session level or in a media
    /// section: what tells one ICE generation from the next.
    var usernameFragment: String? {
        let prefix = "a=ice-ufrag:"
        return lines.first { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }

    /// The candidate lines, with the index of the media section each sits in.
    var candidateLines: [(line: String, mediaIndex: Int)] {
        var mediaIndex = -1
        var found: [(String, Int)] = []
        for line in lines {
            if line.hasPrefix("m=") {
                mediaIndex += 1
            } else if line.hasPrefix("a=candidate:") {
                found.append((String(line.dropFirst(2)), max(mediaIndex, 0)))
            }
        }
        return found
    }

    /// Replaces each media section's candidate lines with what `rewrite` makes of them, in its order, where the first
    /// of them stood.
    mutating func rewriteCandidates(_ rewrite: ([String]) -> [String]) {
        var result: [String] = []
        var pending: [String] = []
        var insertAt: Int?
        func flush() {
            if let index = insertAt {
                result.insert(contentsOf: rewrite(pending).map { "a=" + $0 }, at: index)
            }
            pending = []
            insertAt = nil
        }
        for line in lines {
            if line.hasPrefix("m=") {
                flush()
            }
            if line.hasPrefix("a=candidate:") {
                if insertAt == nil {
                    insertAt = result.count
                }
                pending.append(String(line.dropFirst(2)))
            } else {
                result.append(line)
            }
        }
        flush()
        lines = result
    }
}
