import Foundation

/// Writes one JSONL file per session on the device.
/// Files live in `logs/pending/` until uploaded, then move to `logs/uploaded/`.
final class EventLogger {
    private let fm = FileManager.default
    private let enc: JSONEncoder = {
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]; return e
    }()

    private var root: URL {
        fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FocusFlow/logs", isDirectory: true)
    }
    var pendingDir: URL { dir("pending") }
    var uploadedDir: URL { dir("uploaded") }

    private func dir(_ name: String) -> URL {
        let u = root.appendingPathComponent(name, isDirectory: true)
        try? fm.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func append(_ event: LogEvent) {
        guard var line = try? enc.encode(event) else { return }
        line.append(0x0A)
        let file = pendingDir.appendingPathComponent("\(event.session_id).jsonl")
        if let h = try? FileHandle(forWritingTo: file) {
            defer { try? h.close() }
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: line)
        } else {
            try? line.write(to: file, options: .atomic)
        }
    }

    func events(in file: URL) -> [LogEvent] {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return [] }
        let dec = JSONDecoder()
        return text.split(separator: "\n").compactMap { try? dec.decode(LogEvent.self, from: Data($0.utf8)) }
    }

    func pendingFiles() -> [URL] {
        ((try? fm.contentsOfDirectory(at: pendingDir, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "jsonl" }
    }

    func markUploaded(_ file: URL) {
        let dest = uploadedDir.appendingPathComponent(file.lastPathComponent)
        try? fm.removeItem(at: dest)
        try? fm.moveItem(at: file, to: dest)
    }

    /// All events from every session, combined into one JSONL file for the share sheet.
    func exportAll() -> URL? {
        let files = pendingFiles() + ((try? fm.contentsOfDirectory(at: uploadedDir, includingPropertiesForKeys: nil)) ?? [])
        var out = Data()
        for f in files where f.pathExtension == "jsonl" { if let d = try? Data(contentsOf: f) { out.append(d) } }
        let url = fm.temporaryDirectory.appendingPathComponent("focusflow-events.jsonl")
        guard (try? out.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    func deleteAll() { try? fm.removeItem(at: root) }
}
