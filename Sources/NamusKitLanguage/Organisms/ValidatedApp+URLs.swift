import Foundation

extension ValidatedApp {
    /// The URL a request to `endpoint` goes to, with `arguments` in its path and query: the one place a renderer
    /// builds it, so every renderer encodes parameters the same way.
    ///
    /// Each path parameter becomes exactly one segment and each query parameter one value, percent-encoded with
    /// nothing left but RFC 3986's unreserved characters, so a value such as `../admin`, `a/b`, `%2F` or `?x=1` stays
    /// inside its segment. A path value that's empty, `.` or `..` is refused, and so is any URL that would leave the
    /// backend's base URL. An optional query parameter given no value, or null, is left out.
    ///
    /// ```swift
    /// let url = try app.url(for: "shop.product", arguments: ["id": .string("a1")])
    /// // https://api.example.com/v1/products/a1
    /// ```
    ///
    /// - Throws: ``LanguageError/urlUnavailable(_:)`` with the reason.
    public func url(for endpoint: QualifiedName, arguments: [Identifier: Value]) throws(LanguageError) -> URL {
        do throws(LanguageError.URLFailure) {
            guard let request = self.endpoint(named: endpoint), let base = manifest.backends[request.backend]?.baseURL
            else {
                throw LanguageError.URLFailure.unknownName
            }
            let path = try request.path.map { part throws(LanguageError.URLFailure) in
                switch part {
                case .fixed(let text): return URLComposer.encoded(text)
                case .parameter(let name):
                    guard let value = arguments[name], value != .null else { throw .missingArgument }
                    return try URLComposer.segment(value)
                }
            }
            var query: [String] = []
            for key in request.query.keys.sorted() {
                guard let part = request.query[key] else { continue }
                switch part {
                case .fixed(let text):
                    query.append("\(URLComposer.encoded(key))=\(URLComposer.encoded(text))")
                case .parameter(let name):
                    guard let value = arguments[name], value != .null else {
                        if request.parameters[name]?.isOptional == true { continue }
                        throw .missingArgument
                    }
                    guard let text = URLComposer.text(of: value) else { throw .notScalar }
                    query.append("\(URLComposer.encoded(key))=\(URLComposer.encoded(text))")
                }
            }
            let address = base.absoluteString + path.joined(separator: "/")
                + (query.isEmpty ? "" : "?" + query.joined(separator: "&"))
            return try URLComposer.url(address, within: base)
        } catch {
            throw .urlUnavailable(error)
        }
    }

    /// The web address the manifest's link `name` opens, with `arguments` in place of its `{parameters}`, each
    /// percent-encoded as one segment, as ``url(for:arguments:)`` encodes them.
    ///
    /// - Throws: ``LanguageError/urlUnavailable(_:)`` with the reason.
    public func url(forLink name: Identifier, arguments: [Identifier: Value]) throws(LanguageError) -> URL {
        do throws(LanguageError.URLFailure) {
            guard let link = manifest.links[name] else { throw LanguageError.URLFailure.unknownName }
            var address = ""
            var rest = Substring(link.template)
            while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
                address += rest[..<open]
                guard let parameter = Identifier(rawValue: String(rest[rest.index(after: open)..<close])),
                      let value = arguments[parameter], value != .null else {
                    throw LanguageError.URLFailure.missingArgument
                }
                address += try URLComposer.segment(value)
                rest = rest[rest.index(after: close)...]
            }
            address += rest
            // The base is the address up to its first parameter: its scheme, host and fixed path.
            let fixed = link.template.prefix { $0 != "{" }
            guard let base = URL(string: String(fixed)) else { throw LanguageError.URLFailure.outsideBase }
            return try URLComposer.url(address, within: base)
        } catch {
            throw .urlUnavailable(error)
        }
    }
}
