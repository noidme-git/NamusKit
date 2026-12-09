import Foundation
import NamusKitCore
import Testing

/// Which types log, under which category, and which don't, with the reason.
enum LogCoverage {
    /// Each logging type's source, relative to the kit's sources, and the category it writes under.
    static let categories: [String: String] = [
        "Organisms/PeerSession.swift": "rtc.session",
        "Organisms/PeerCallMedia.swift": "rtc.call-media",
        "Organisms/CallAudio.swift": "rtc.audio",
        "Organisms/SystemCallAudioSession.swift": "rtc.audio-session",
        "Templates/CallConnectionReporter.swift": "rtc.call-reporter",
        "Pages/LoopbackCall.swift": "rtc.example"
    ]

    /// The sources that don't log, and why.
    static let silent: [String: String] = [
        "Atoms/AudioEncoding.swift": "values",
        "Atoms/CallAudioSession.swift": "a seam and its values; its implementations log",
        "Atoms/CandidatePair.swift": "a value",
        "Atoms/CodecPreferences.swift": "values and pure negotiation",
        "Atoms/ConnectionState.swift": "values",
        "Atoms/DataChannelConfiguration.swift": "a value",
        "Atoms/ICECandidate.swift": "a value, checked as it's made; the session logs what it does with one",
        "Atoms/ICEServer.swift": "a value",
        "Atoms/MediaKind.swift": "a value",
        "Atoms/PeerConnectionConfiguration.swift": "a value",
        "Atoms/PeerConnectionEngine.swift": "the seam; the session logs every call through it",
        "Atoms/PeerConnectionEvent.swift": "a value",
        "Atoms/PeerTrust.swift": "a value",
        "Atoms/QualityTier.swift": "values",
        "Atoms/RTCError.swift": "an error, which the code that meets it logs",
        "Atoms/SessionDescription.swift": "a value",
        "Atoms/StatisticsEntry.swift": "a value",
        "Molecules/CallAudioPolicy.swift": "a pure policy; CallAudio logs its decisions",
        "Molecules/CallQuality.swift": "pure parsing of a report; the session logs the reading",
        "Molecules/CandidateFilter.swift": "a pure filter; the session logs each verdict",
        "Molecules/DescriptionTuner.swift": "pure text changes; the session logs the encodings that follow",
        "Molecules/GatheringWait.swift": "pure timing; the session logs the wait",
        "Molecules/ICEPolicy.swift": "a pure policy; the session logs its decisions",
        "Molecules/RecoveryPolicy.swift": "a pure policy; the session logs each recovery",
        "Molecules/SDPLines.swift": "pure text handling",
        "Organisms/InMemoryCallAudioSession.swift": "a stand-in for tests; fakes don't log",
        "Organisms/InMemoryPeerConnection.swift": "a stand-in for tests; fakes don't log",
        "Organisms/InMemoryPeerConnection+Samples.swift": "a stand-in's sample values",
        "Organisms/InMemoryPeerConnectionEngine.swift": "a stand-in for tests; fakes don't log"
    ]

    /// The kit's sources.
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appending(path: "Sources/NamusKitRTC")

    static func source(_ path: String) throws -> String {
        try String(contentsOf: sources.appending(path: path), encoding: .utf8)
    }

    /// Whether `source` writes to a log.
    static func logs(_ source: String) -> Bool {
        source.contains(#/\blog\.(debug|info|notice|warning|error|write)\(/#)
    }
}

extension LogCoverageTests {
    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(found, "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
                sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show an
    /// address, a candidate line, a description's text, a label the app passed in, or an identifier in the clear.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(!entries.isEmpty, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        let forbidden = [
            "zebra", "2001:db8", "192.0.2", "198.51.100", "203.0.113", "candidate:", "typ ", "v=0", "opus",
            "a=", "example.com"
        ]
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let message = entry.message.lowercased()
            for word in forbidden {
                #expect(!message.contains(word), "\(entry.message)", sourceLocation: sourceLocation)
            }
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(!showsIdentifier, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}
