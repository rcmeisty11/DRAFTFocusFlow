import Foundation
import Observation

enum Sensitivity: String, CaseIterable, Identifiable {
    case gentle, balanced, proactive
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    /// Added to the model's base threshold.
    var thresholdOffset: Double {
        switch self { case .gentle: return 0.15; case .balanced: return 0; case .proactive: return -0.15 }
    }
    var blurb: String {
        switch self {
        case .gentle: return "Only steps in when it is fairly sure."
        case .balanced: return "The default."
        case .proactive: return "Steps in earlier and more often."
        }
    }
}

enum StudyMode: String, CaseIterable, Identifiable {
    case companion, timer
    var id: String { rawValue }
    /// Value written to the `condition` field of each event.
    var condition: String { self == .companion ? "companion" : "timer" }
}

/// User preferences, persisted to UserDefaults. Predictions never override these.
@Observable
final class Preferences {
    private let d = UserDefaults.standard

    var participantID: String? { didSet { d.set(participantID, forKey: "participantID") } }
    var consented: Bool { didSet { d.set(consented, forKey: "consented") } }
    var sensitivity: Sensitivity { didSet { d.set(sensitivity.rawValue, forKey: "sensitivity") } }
    var breaksOn: Bool { didSet { d.set(breaksOn, forKey: "breaksOn") } }
    var refocusOn: Bool { didSet { d.set(refocusOn, forKey: "refocusOn") } }
    var quietPeriod: Bool { didSet { d.set(quietPeriod, forKey: "quietPeriod") } }
    var cooldownMinutes: Int { didSet { d.set(cooldownMinutes, forKey: "cooldownMinutes") } }
    var checkinEveryMinutes: Int { didSet { d.set(checkinEveryMinutes, forKey: "checkinEveryMinutes") } }
    var lastTask: String { didSet { d.set(lastTask, forKey: "lastTask") } }
    var lastGoal: String { didSet { d.set(lastGoal, forKey: "lastGoal") } }
    var plannedMinutes: Int { didSet { d.set(plannedMinutes, forKey: "plannedMinutes") } }
    var mode: StudyMode { didSet { d.set(mode.rawValue, forKey: "mode") } }

    init() {
        participantID = d.string(forKey: "participantID")
        consented = d.bool(forKey: "consented")
        sensitivity = Sensitivity(rawValue: d.string(forKey: "sensitivity") ?? "") ?? .balanced
        breaksOn = d.object(forKey: "breaksOn") as? Bool ?? true
        refocusOn = d.object(forKey: "refocusOn") as? Bool ?? true
        quietPeriod = d.bool(forKey: "quietPeriod")
        cooldownMinutes = d.object(forKey: "cooldownMinutes") as? Int ?? 20
        checkinEveryMinutes = d.object(forKey: "checkinEveryMinutes") as? Int ?? 15
        lastTask = d.string(forKey: "lastTask") ?? ""
        lastGoal = d.string(forKey: "lastGoal") ?? ""
        plannedMinutes = d.object(forKey: "plannedMinutes") as? Int ?? 45
        mode = StudyMode(rawValue: d.string(forKey: "mode") ?? "") ?? .companion
    }
}
