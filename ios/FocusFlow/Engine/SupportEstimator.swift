import Foundation

/// Features over the trailing 5-minute window. Names match docs/data-schema.md.
struct FeatureVector {
    var session_elapsed_minutes: Double
    var background_events_last_5m: Int
    var background_seconds_last_5m: Int
    var minutes_since_last_break: Double
    var pickups_last_5m: Int
    var previous_checkin: Int?

    var has_previous_response: Int { previous_checkin == nil ? 0 : 1 }
    /// 0 when there is no previous answer; otherwise how far below "3 / 5" it was.
    var previous_checkin_deficit: Double { previous_checkin.map { Double(3 - $0) } ?? 0 }

    func value(named name: String) -> Double? {
        switch name {
        case "session_elapsed_minutes": return session_elapsed_minutes
        case "background_events_last_5m": return Double(background_events_last_5m)
        case "background_seconds_last_5m": return Double(background_seconds_last_5m)
        case "minutes_since_last_break": return minutes_since_last_break
        case "pickups_last_5m": return Double(pickups_last_5m)
        case "has_previous_response": return Double(has_previous_response)
        case "previous_checkin_deficit": return previous_checkin_deficit
        default: return nil
        }
    }

    var snapshot: JSONValue {
        [
            "session_elapsed_minutes": .num(session_elapsed_minutes, places: 2),
            "background_events_last_5m": .int(background_events_last_5m),
            "background_seconds_last_5m": .int(background_seconds_last_5m),
            "minutes_since_last_break": .num(minutes_since_last_break, places: 2),
            "pickups_last_5m": .int(pickups_last_5m),
            "previous_support_response": previous_checkin.map { .int($0) } ?? .null,
            "has_previous_response": .int(has_previous_response),
        ]
    }
}

/// Logistic model in the export format planned in ios/README.md:
/// feature order, coefficients, intercept, threshold, version.
/// Rohit's trained model can replace the demo weights by bundling `support_model.json`.
struct LogisticModel: Codable {
    var version: String
    var feature_order: [String]
    var coefficients: [Double]
    var intercept: Double
    var threshold: Double

    /// Hand-set weights for the draft. NOT trained.
    static let demo = LogisticModel(
        version: "demo-0.1",
        feature_order: ["background_events_last_5m", "background_seconds_last_5m", "minutes_since_last_break", "pickups_last_5m", "previous_checkin_deficit"],
        coefficients: [0.9, 0.012, 0.065, 0.35, 0.5],
        intercept: -3.2,
        threshold: 0.55
    )

    static func loadBundled() -> LogisticModel? {
        guard let url = Bundle.main.url(forResource: "support_model", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(LogisticModel.self, from: data),
              m.feature_order.count == m.coefficients.count else { return nil }
        return m
    }

    /// nil if a feature the model needs is unavailable, which triggers the rules fallback.
    func score(_ f: FeatureVector) -> Double? {
        var z = intercept
        for (name, w) in zip(feature_order, coefficients) {
            guard let x = f.value(named: name) else { return nil }
            z += w * x
        }
        return 1 / (1 + exp(-z))
    }
}

enum RulesBaseline {
    static let version = "rules-0.1"
    /// ≥2 exits in 5 min, or ≥45 min without a break.
    static func fires(_ f: FeatureVector) -> Bool {
        f.background_events_last_5m >= 2 || f.minutes_since_last_break >= 45
    }
}

struct Estimate {
    let score: Double?
    let threshold: Double
    let fire: Bool
    let source: String     // model version or rules version
    let rulesWouldFire: Bool
}

struct SupportEstimator {
    var model: LogisticModel? = LogisticModel.loadBundled() ?? .demo
    var modelEnabled = true   // debug switch to exercise the fallback

    func estimate(_ f: FeatureVector, sensitivity: Sensitivity) -> Estimate {
        let rules = RulesBaseline.fires(f)
        if modelEnabled, let m = model, let s = m.score(f) {
            let t = min(0.95, max(0.05, m.threshold + sensitivity.thresholdOffset))
            return Estimate(score: s, threshold: t, fire: s >= t, source: m.version, rulesWouldFire: rules)
        }
        return Estimate(score: nil, threshold: 0, fire: rules, source: RulesBaseline.version, rulesWouldFire: rules)
    }
}

/// Decides whether the companion may step in. Cooldowns and preferences always win over the model.
enum InterventionPolicy {
    static let version = "policy-0.1"
    static let warmupMinutes = 5.0

    struct Context {
        var elapsed: Double
        var lastInterventionAt: Double?
        var snoozeUntil: Double
        var paused: Bool
        var onBreak: Bool
        var promptOpen: Bool
    }

    static func blockers(_ c: Context, prefs: Preferences) -> [String] {
        var b: [String] = []
        if prefs.mode != .companion { b.append("timer-only mode") }
        if c.paused { b.append("paused") }
        if c.onBreak { b.append("on a break") }
        if c.promptOpen { b.append("prompt already open") }
        if c.elapsed < warmupMinutes { b.append("warm-up") }
        if let last = c.lastInterventionAt, c.elapsed - last < Double(prefs.cooldownMinutes) { b.append("cooldown") }
        if c.elapsed < c.snoozeUntil { b.append("snoozed") }
        if prefs.quietPeriod { b.append("quiet period") }
        if !prefs.breaksOn && !prefs.refocusOn { b.append("all interventions off") }
        return b
    }

    static func chooseType(_ f: FeatureVector, prefs: Preferences) -> InterventionType {
        if prefs.breaksOn && (f.minutes_since_last_break >= 40 || !prefs.refocusOn) { return .breakSuggestion }
        return .refocus
    }

    /// One-line, plain-language reason built from the strongest signals.
    static func explanation(_ f: FeatureVector) -> String {
        var parts: [String] = []
        let sb = Int(f.minutes_since_last_break.rounded())
        if sb >= 30 { parts.append("studied \(sb) min without a break") }
        if f.background_events_last_5m > 0 { parts.append("left the app \(f.background_events_last_5m) time\(f.background_events_last_5m == 1 ? "" : "s") in the last 5 min") }
        if f.pickups_last_5m > 0 { parts.append("picked up your phone \(f.pickups_last_5m) time\(f.pickups_last_5m == 1 ? "" : "s")") }
        if let p = f.previous_checkin, p <= 2 { parts.append("rated your focus \(p)/5 at the last check-in") }
        if parts.isEmpty { parts.append("shown a pattern that sometimes comes before drifting") }
        let joined = parts.count > 1 ? parts.dropLast().joined(separator: ", ") + " and " + parts.last! : parts[0]
        return "You've \(joined). This is a guess, not a judgment."
    }
}
