import Foundation
import NamusKitWire

extension Linker {
    // MARK: Data files

    mutating func checkDataFiles() {
        var endpointCount = 0
        var usedBundled: Set<String> = []
        for id in project.dataFiles.keys.sorted() {
            guard let located = project.dataFiles[id] else { continue }
            let data = located.value
            let file = located.path
            endpointCount += data.endpoints.count
            for name in data.endpoints.keys.sorted() {
                guard let endpoint = data.endpoints[name] else { continue }
                checkEndpoint(
                    endpoint,
                    file: file,
                    at: JSONPointer.root.appending("endpoints").appending(name.rawValue)
                )
            }
            for name in data.sources.keys.sorted() {
                guard let source = data.sources[name] else { continue }
                let pointer = JSONPointer.root.appending("sources").appending(name.rawValue)
                if case .bundled(let bundled, _) = source.origin { usedBundled.insert(bundled) }
                checkSource(source, in: data, file: file, at: pointer)
            }
        }
        if endpointCount > limits.endpoints {
            report(
                .outOfRange,
                file: manifest.path,
                at: .root,
                "The app's data files have at most \(limits.endpoints) endpoints; they have \(endpointCount)."
            )
        }
        for name in project.bundled.keys.sorted() where !usedBundled.contains(name) {
            report(
                .unexpectedFile,
                .warning,
                file: "data/\(name)",
                at: .root,
                "No static source names this file, so it's never read."
            )
        }
    }

    private mutating func checkEndpoint(_ endpoint: DataDefinition.Endpoint, file: String, at pointer: JSONPointer) {
        if manifest.value.backends[endpoint.backend] == nil {
            report(
                .unknownBackend,
                file: file,
                at: pointer.appending("backend"),
                "The manifest has no backend named \(endpoint.backend).",
                naming: endpoint.backend.rawValue,
                among: manifest.value.backends.keys.map(\.rawValue)
            )
        }
        for name in endpoint.parameters.keys.sorted() {
            if let type = endpoint.parameters[name] {
                checkDeclaredType(type, file: file, at: pointer.appending("params").appending(name.rawValue))
            }
        }
        func checkPart(_ parameter: Identifier, at partPointer: JSONPointer, allowsOptional: Bool) {
            guard let type = endpoint.parameters[parameter] else {
                return report(
                    .parameterMismatch,
                    file: file,
                    at: partPointer,
                    "The endpoint has no parameter named \(parameter). Declare it in params."
                )
            }
            if !Self.isScalar(type) || (!allowsOptional && type.isOptional) {
                report(
                    .typeMismatch,
                    file: file,
                    at: partPointer,
                    "A path segment takes one plain value, never missing; a query value takes one plain value."
                )
            }
        }
        for (index, part) in endpoint.path.enumerated() {
            if case .parameter(let parameter) = part {
                checkPart(parameter, at: pointer.appending("path").appending(index), allowsOptional: false)
            }
        }
        for key in endpoint.query.keys.sorted() {
            if case .parameter(let parameter)? = endpoint.query[key] {
                checkPart(parameter, at: pointer.appending("query").appending(key), allowsOptional: true)
            }
        }
        for key in endpoint.body.keys.sorted() {
            if let parameter = endpoint.body[key], endpoint.parameters[parameter] == nil {
                report(
                    .parameterMismatch,
                    file: file,
                    at: pointer.appending("body").appending(key.rawValue),
                    "The endpoint has no parameter named \(parameter). Declare it in params."
                )
            }
        }
        checkDeclaredType(endpoint.response, file: file, at: pointer.appending("response"))
        if let maximum = endpoint.maximumResponseBytes, maximum > limits.declaredResponseBytes {
            report(
                .outOfRange,
                file: file,
                at: pointer.appending("maxResponseBytes"),
                "A response has at most \(limits.declaredResponseBytes) bytes."
            )
        }
        checkLongerThanNone(
            endpoint.timeout,
            file: file,
            at: pointer.appending("timeout"),
            "A call is given a time longer than none to answer, such as PT30S."
        )
    }

    private mutating func checkSource(
        _ source: DataDefinition.Source,
        in data: DataDefinition,
        file: String,
        at pointer: JSONPointer
    ) {
        switch source.origin {
        case .endpoint(let name):
            if let endpoint = data.endpoints[name] {
                if endpoint.method != .get {
                    report(
                        .notOneOf,
                        file: file,
                        at: pointer.appending("endpoint"),
                        "A source reads with GET; send writes with api.send."
                    )
                }
            } else {
                report(
                    .unknownEndpoint,
                    file: file,
                    at: pointer.appending("endpoint"),
                    "This data file has no endpoint named \(name).",
                    naming: name.rawValue,
                    among: data.endpoints.keys.map(\.rawValue)
                )
            }
        case .provider(let name):
            if let provider = vocabulary.providers[name] {
                if source.pageSize != nil && !provider.isPaged {
                    report(
                        .notOneOf,
                        file: file,
                        at: pointer.appending("pageSize"),
                        "The provider \(name) doesn't page, so it takes no pageSize."
                    )
                }
            } else {
                report(
                    .unknownProvider,
                    file: file,
                    at: pointer.appending("provider"),
                    "No kit and nothing in the app's Swift registers a provider named \(name).",
                    naming: name.rawValue,
                    among: vocabulary.providers.keys.map(\.rawValue)
                )
            }
        case .socket(let socket):
            if manifest.value.backends[socket.backend] == nil {
                report(
                    .unknownBackend,
                    file: file,
                    at: pointer.appending("socket").appending("backend"),
                    "The manifest has no backend named \(socket.backend).",
                    naming: socket.backend.rawValue,
                    among: manifest.value.backends.keys.map(\.rawValue)
                )
            }
            checkDeclaredType(socket.message, file: file, at: pointer.appending("socket").appending("message"))
        case .bundled(let name, let type):
            guard checkDeclaredType(type, file: file, at: pointer.appending("staticType")) else { return }
            guard let bytes = project.bundled[name] else {
                return report(
                    .unknownSource,
                    file: file,
                    at: pointer.appending("static"),
                    "There's no file data/\(name)."
                )
            }
            checkBundledContent(bytes, name: name, as: type)
        }
        checkLongerThanNone(
            source.cache?.maximumAge,
            file: file,
            at: pointer.appending("cache").appending("maxAge"),
            "A value is kept fresh for a time longer than none, such as PT5M; a source that keeps nothing has no cache."
        )
        if source.isSensitive, source.cache?.storage == .disk {
            report(
                .sensitivePersisted,
                file: file,
                at: pointer.appending("cache").appending("storage"),
                "A sensitive source is never cached on disk; use memory."
            )
        }
    }

    private mutating func checkBundledContent(_ bytes: Data, name: String, as type: ValueType) {
        let file = "data/\(name)"
        guard bytes.count <= limits.fileBytes else {
            return report(
                .fileTooLarge,
                file: file,
                at: .root,
                "Bundled content has at most \(limits.fileBytes) bytes."
            )
        }
        guard let json = try? JSONValue(parsing: bytes) else {
            return report(.invalidJSON, file: file, at: .root, "Bundled content is strict JSON.")
        }
        var reader = contentReader
        guard let value = reader.read(json, as: type), reader.droppedItems == 0 else {
            return report(
                .contentMismatch,
                file: file,
                at: .root,
                "The content doesn't fit its declared type \(type): every item and field fits, with no item dropped."
            )
        }
        bundledContent[name] = value
    }
}
