import Foundation

/// A JSON value for event payloads, so events round-trip to JSONL and Firestore unchanged.
enum JSONValue: Codable, Equatable {
    case string(String), int(Int), double(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    /// Plain Foundation value for the Firestore SDK.
    var foundationValue: Any {
        switch self {
        case .string(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .bool(let v): return v
        case .object(let v): return v.mapValues { $0.foundationValue }
        case .array(let v): return v.map { $0.foundationValue }
        case .null: return NSNull()
        }
    }

    static func num(_ d: Double, places: Int = 3) -> JSONValue {
        let p = pow(10.0, Double(places))
        return .double((d * p).rounded() / p)
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByBooleanLiteral, ExpressibleByFloatLiteral, ExpressibleByNilLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral v: String) { self = .string(v) }
    init(integerLiteral v: Int) { self = .int(v) }
    init(booleanLiteral v: Bool) { self = .bool(v) }
    init(floatLiteral v: Double) { self = .double(v) }
    init(nilLiteral: ()) { self = .null }
    init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(uniqueKeysWithValues: elements)) }
}

enum EventType: String {
    case sessionStarted = "session_started", sessionPaused = "session_paused", sessionResumed = "session_resumed", sessionEnded = "session_ended"
    case appBackgrounded = "app_backgrounded", appForegrounded = "app_foregrounded"
    case checkinShown = "checkin_shown", checkinAnswered = "checkin_answered"
    case interventionShown = "intervention_shown", interventionResponded = "intervention_responded", interventionRated = "intervention_rated"
    case deviceMotion = "device_motion"
    case onTrackShown = "on_track_shown", onTrackAnswered = "on_track_answered"
}

/// One line of the JSONL log. Field names match docs/data-schema.md (v0.1).
struct LogEvent: Codable, Identifiable {
    var schema_version = "0.1"
    var participant_id: String
    var session_id: String
    var event_id: String
    var timestamp_utc: String
    var event_type: String
    var condition: String
    var payload: [String: JSONValue]

    var id: String { event_id }

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    func firestoreData(uid: String) -> [String: Any] {
        [
            "schema_version": schema_version, "participant_id": participant_id, "session_id": session_id,
            "event_id": event_id, "timestamp_utc": timestamp_utc, "event_type": event_type,
            "condition": condition, "payload": payload.mapValues { $0.foundationValue }, "uid": uid,
        ]
    }
}
