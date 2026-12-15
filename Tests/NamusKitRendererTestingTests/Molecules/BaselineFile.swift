import Foundation

/// The one rule for changing the baseline table: a test writes it only when its run asks with
/// `NAMUSKIT_UPDATE_BASELINE=1`, and reports every difference, written or not.
enum BaselineFile {
    /// The environment variable that lets a run write the table.
    static let flag = "NAMUSKIT_UPDATE_BASELINE"

    /// Whether a run with `environment` may write the table: only when it sets ``flag`` to `1`.
    static func isRecording(in environment: [String: String]) -> Bool {
        environment[flag] == "1"
    }

    /// Compares `measured` with the table at `url`, and writes it there only when `recording`.
    ///
    /// - Returns: One line for each problem, for the test to report, followed by each leaf that changed; none when the
    ///   table holds exactly `measured`. A table written because it was missing or different is reported too, so a
    ///   run with the flag never passes over a change in silence.
    static func check(_ measured: Data, against url: URL, recording: Bool) throws -> [String] {
        let stored = try? Data(contentsOf: url)
        guard stored != measured else { return [] }
        let changes = differences(from: stored ?? Data(), to: measured)
        let name = url.lastPathComponent
        if recording {
            try measured.write(to: url, options: .atomic)
            return ["Recorded \(name) anew with what was measured: review each change before committing it"] + changes
        }
        let problem = stored == nil
            ? "\(name) is missing: run the tests with \(flag)=1 to record it"
            : "\(name) differs from what was measured: run the tests with \(flag)=1 to record it"
        return [problem] + changes
    }

    /// The leaves that differ between two tables, one line each, as `path: old → new`.
    static func differences(from old: Data, to new: Data) -> [String] {
        let before = leaves(of: old)
        let after = leaves(of: new)
        return Set(before.keys).union(after.keys).sorted().compactMap { path in
            before[path] == after[path] ? nil : "\(path): \(before[path] ?? "none") → \(after[path] ?? "none")"
        }
    }

    /// Every leaf of a JSON document by its path, such as `limits.formulaSteps.measured`; none when it isn't JSON.
    static func leaves(of data: Data) -> [String: String] {
        var leaves: [String: String] = [:]
        func visit(_ value: Any, at path: String) {
            if let object = value as? [String: Any] {
                for (key, member) in object { visit(member, at: path.isEmpty ? key : "\(path).\(key)") }
            } else if let array = value as? [Any] {
                for (index, element) in array.enumerated() { visit(element, at: "\(path).\(index)") }
            } else {
                leaves[path] = "\(value)"
            }
        }
        if let object = try? JSONSerialization.jsonObject(with: data) { visit(object, at: "") }
        return leaves
    }
}
