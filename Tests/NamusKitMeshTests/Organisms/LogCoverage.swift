import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitMesh")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /mesh(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every branch no test drives still logs, as the sources say")
    func everyUndrivenBranchIsStillInTheSources() throws {
        let sources = try PublicTypes.sourceText(ofKit: "NamusKitMesh")
        for (fragment, reason) in LogCoverage.undriven {
            #expect(sources.contains(fragment), "No longer in the sources: \(fragment)")
            #expect(reason.isEmpty == false, "\(fragment) has no reason")
        }
        let files = try LogCall.all(inKit: "NamusKitMesh").map(\.file)
        for (type, reason) in LogCoverage.undrivenTypes {
            #expect(files.contains { LogCoverage.isFile($0, of: type) }, "\(type) no longer logs")
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
    }

    @Test("Every log call in the sources is asserted by a log coverage test, or listed as undriven")
    func everyLogCallIsAssertedOrListed() throws {
        let asserted = try LogCall.assertedText(ofKit: "NamusKitMesh")
        for call in try LogCall.all(inKit: "NamusKitMesh")
        where !LogCoverage.undrivenTypes.keys.contains(where: { LogCoverage.isFile(call.file, of: $0) }) {
            let isListed = LogCoverage.undriven.keys.contains { $0.contains(call.fragment) }
            #expect(asserted.contains(call.fragment) || isListed, "Neither asserted nor listed as undriven: \(call)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Mesh": "mesh",
        "BluetoothRadio": "mesh.bluetooth"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "MeshError": "A value: the error this kit throws, which the mesh logs as its case.",
        "InMemoryAirspace": "A stand-in for tests and previews: fakes don't log.",
        "InMemoryRadio": "A stand-in for tests and previews: fakes don't log."
    ]

    /// The types whose logging no test brings about, each with the reason: every line in their files.
    static let undrivenTypes: [String: String] = [
        "BluetoothRadio": "Every Bluetooth radio entry needs Core Bluetooth and a device in range."
    ]

    /// Whether the source file named `file` holds `type` or an extension of it, by the kit's file naming.
    static func isFile(_ file: String, of type: String) -> Bool {
        file == "\(type).swift" || file.hasPrefix("\(type)+")
    }

    /// The logging lines that no test brings about, as they're written in the sources, each with the reason. Each
    /// holds the longest piece of literal text of its line's message, which is how ``LogCall`` knows the line.
    static let undriven: [String: String] = [
        #"A write to \(redacted: link) failed"#: "A write fails only on a radio whose link drops while it writes.",
        #"Stopped writing to \(redacted: link)"#: "A writer stops so only when its link closes as it writes.",
        #"Couldn't answer a link's challenge"#: "Answering signs with the device's key, which fails only when broken.",
        #"Couldn't sign an announce"#: "Signing fails only with a broken key."
    ]
}
