import Foundation

enum InterventionType: String, Codable { case breakSuggestion = "break", refocus }
enum InterventionResponse: String, Codable { case accept, snooze, dismiss }

struct CheckIn: Identifiable, Codable {
    let id: String
    let atMinute: Double
    var rating: Int?
    var pulling: String?
}

struct Intervention: Identifiable, Codable {
    let id: String
    let type: InterventionType
    let atMinute: Double
    let score: Double?
    let explanation: String
    let userInitiated: Bool
    var delivery: String
    var response: InterventionResponse?
}

/// What is kept after a session ends. Drives the summary and the dashboard.
struct SessionSummary: Identifiable, Codable {
    let id: String
    let date: Date
    let task: String
    let mode: String
    let plannedMinutes: Int
    let studiedMinutes: Double
    let awayMinutes: Double
    let pauses: Int
    let exitMinutes: [Double]
    let checkins: [CheckIn]
    let interventions: [Intervention]
    var helpful: String?
    var tryNext: String?

    var focusedMinutes: Double { max(0, studiedMinutes - awayMinutes) }
    var averageCheckin: Double? {
        let r = checkins.compactMap(\.rating)
        return r.isEmpty ? nil : Double(r.reduce(0, +)) / Double(r.count)
    }
}

/// Persists session summaries as a small JSON file in Application Support.
enum SummaryStore {
    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FocusFlow", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("summaries.json")
    }

    static func load() -> [SessionSummary] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([SessionSummary].self, from: data)) ?? []
    }

    static func save(_ items: [SessionSummary]) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? enc.encode(items).write(to: url, options: .atomic)
    }
}
