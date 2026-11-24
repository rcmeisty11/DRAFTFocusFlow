import Foundation
import Observation
import SwiftUI
import UIKit

enum Screen: Equatable { case home, active, onBreak, summary }

enum ResumeReason: Equatable { case afterBreak, afterRefocus, afterAway(minutes: Int) }

/// How a stretch out of the app is counted, decided when the student comes back.
enum ReturnKind: String {
    case onTheMove = "on_the_move"          // walked/drove around: counts, even if the phone was locked
    case phoneDown = "phone_down"           // phone locked and still: doesn't count
    case appSwitch = "app_switch"           // short trip out, no lock seen: counts
    case assumedFocused = "assumed_focused" // longer, no lock seen, phone still: doesn't count
    var countsAsAway: Bool { self == .onTheMove || self == .appSwitch }
}

enum OnTrackAnswer: String { case onTrack = "on_track", notSure = "not_sure", behind }

/// Prompts drawn over the current screen.
enum Overlay: Identifiable {
    case checkin(CheckIn)
    case intervention(Intervention)
    case resume(ResumeReason)
    case onTrack(minutesOut: Int)
    case hand

    var id: String {
        switch self {
        case .checkin(let c): return c.id
        case .intervention(let i): return i.id
        case .resume: return "resume"
        case .onTrack: return "on_track"
        case .hand: return "hand"
        }
    }
}

struct ActiveSession {
    let id: String
    let task: String
    let goal: String
    let planned: Int
    let mode: StudyMode
    let start: Date
    var pausedTotal: TimeInterval = 0
    var pauseStart: Date?
    var breakTotal: TimeInterval = 0
    var breakStart: Date?
    var breakEnd: Date?
    var awayStart: Date?
    var awayIntervals: [(Date, Date)] = []
    /// A lock was detected during the current time out of the app (see `ReturnKind`).
    var awayIsLock = false
    var lockSource: String?
    var exits: [Date] = []
    var pickups: [Date] = []
    var pauses = 0
    var checkins: [CheckIn] = []
    var nextCheckinAt: Double
    var lastBreakAt: Double = 0
    var lastInterventionAt: Double?
    var snoozeUntil: Double = 0
    var interventions: [Intervention] = []
    var nextStep = ""
    var refocusNotificationScheduled = false
    var refocusNotificationHandled = false
}

/// Runs a study session: clock → sensing → features → estimate → policy → intervention → logging.
@Observable
final class SessionEngine {
    let prefs: Preferences
    var estimator = SupportEstimator()

    var screen: Screen = .home
    var session: ActiveSession?
    var overlay: Overlay?
    var lastSummary: SessionSummary?
    var summaries: [SessionSummary] = SummaryStore.load()
    var now = Date()
    var uploadStatus: LogUploader.Status = .idle
    var pendingUploads = 0
    var motionAvailable: Bool { motion.isAvailable }

    @ObservationIgnored private let logger = EventLogger()
    @ObservationIgnored private lazy var uploader = LogUploader(logger: logger)
    @ObservationIgnored private let motion = MotionMonitor()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isForeground = true
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var lockPoll: Timer?
    @ObservationIgnored private let motionHistory = MotionHistory()
    /// True between returning to the app and classifying the time out (motion history query).
    @ObservationIgnored private var returnPending = false
    /// Debug-only time skip, so a 45-minute session can be demoed in a few minutes.
    @ObservationIgnored private var simOffset: TimeInterval = 0

    init(prefs: Preferences) {
        self.prefs = prefs
        Notifications.shared.onOpen = { [weak self] id in self?.notificationOpened(id) }
        motion.onPickup = { [weak self] in self?.recordPickup(simulated: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            DispatchQueue.main.async { self?.tick() }
        }
        // Fires ~10 s after the phone locks (when it has a passcode). We keep a short background
        // task alive after leaving the app so this can arrive.
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.deviceLocked(source: "protected_data_notification") }
        uploadPending()
    }

    // MARK: Clock

    private func clock() -> Date { Date().addingTimeInterval(simOffset) }

    func elapsed(_ s: ActiveSession, at t: Date) -> Double {
        var secs = t.timeIntervalSince(s.start) - s.pausedTotal - s.breakTotal
        if let p = s.pauseStart { secs -= t.timeIntervalSince(p) }
        if let b = s.breakStart { secs -= t.timeIntervalSince(b) }
        return max(0, secs / 60)
    }

    var elapsedNow: Double { session.map { elapsed($0, at: now) } ?? 0 }
    var remainingSeconds: Int { session.map { max(0, Int((Double($0.planned) - elapsed($0, at: now)) * 60)) } ?? 0 }
    var breakRemainingSeconds: Int { max(0, Int(session?.breakEnd?.timeIntervalSince(now) ?? 0)) }

    // MARK: Features & estimate

    func features() -> FeatureVector? {
        guard let s = session else { return nil }
        let t = clock(), lo = t.addingTimeInterval(-300)
        let intervals = s.awayIntervals
        var away = 0.0
        for (a, b) in intervals { let o = min(b, t).timeIntervalSince(max(a, lo)); if o > 0 { away += o } }
        let el = elapsed(s, at: t)
        return FeatureVector(
            session_elapsed_minutes: el,
            background_events_last_5m: s.exits.filter { $0 > lo }.count,
            background_seconds_last_5m: min(300, Int(away)),
            minutes_since_last_break: el - s.lastBreakAt,
            pickups_last_5m: s.pickups.filter { $0 > lo }.count,
            previous_checkin: s.checkins.last(where: { $0.rating != nil })?.rating
        )
    }

    var currentEstimate: Estimate? { features().map { estimator.estimate($0, sensitivity: prefs.sensitivity) } }

    private func policyContext(elapsedOverride: Double? = nil) -> InterventionPolicy.Context? {
        guard let s = session else { return nil }
        return .init(elapsed: elapsedOverride ?? elapsed(s, at: clock()), lastInterventionAt: s.lastInterventionAt,
                     snoozeUntil: s.snoozeUntil, paused: s.pauseStart != nil, onBreak: screen == .onBreak, promptOpen: overlay != nil)
    }

    var currentBlockers: [String] { policyContext().map { InterventionPolicy.blockers($0, prefs: prefs) } ?? [] }

    // MARK: Logging

    private func log(_ type: EventType, _ payload: [String: JSONValue] = [:], sessionID: String? = nil, condition: String? = nil) {
        guard let pid = prefs.participantID, let sid = sessionID ?? session?.id else { return }
        logger.append(LogEvent(
            participant_id: pid, session_id: sid, event_id: UUID().uuidString.lowercased(),
            timestamp_utc: LogEvent.iso.string(from: clock()), event_type: type.rawValue,
            condition: condition ?? (session?.mode ?? prefs.mode).condition, payload: payload))
    }

    private func shortID(_ prefix: String) -> String { prefix + UUID().uuidString.prefix(8).lowercased() }

    // MARK: Session lifecycle

    func startSession(task: String, goal: String) {
        guard prefs.participantID != nil else { return }
        simOffset = 0
        session = ActiveSession(id: "s_" + UUID().uuidString.lowercased(), task: task, goal: goal, planned: prefs.plannedMinutes,
                                mode: prefs.mode, start: Date(), nextCheckinAt: Double(prefs.checkinEveryMinutes))
        now = clock()
        log(.sessionStarted, [
            "planned_minutes": .int(prefs.plannedMinutes), "mode": .string(prefs.mode.rawValue),
            "sensitivity": .string(prefs.sensitivity.rawValue), "cooldown_minutes": .int(prefs.cooldownMinutes),
            "checkin_every_minutes": .int(prefs.checkinEveryMinutes), "has_goal": .bool(!goal.isEmpty),
            "model_version": .string(estimator.model?.version ?? "none"), "policy_version": .string(InterventionPolicy.version),
            "motion_available": .bool(motion.isAvailable),
        ])
        screen = .active
        overlay = nil
        motion.start()
        Notifications.shared.requestPermission()
        motionHistory.requestPermission()
    }

    func tick() {
        now = clock()
        guard let s = session, isForeground, !returnPending else { return }
        if s.pauseStart != nil { return }
        if screen == .onBreak {
            if let end = s.breakEnd, now >= end { endBreak(early: false) }
            return
        }
        guard screen == .active else { return }
        let el = elapsed(s, at: now)
        if el >= Double(s.planned) { endSession(); return }
        if el >= s.nextCheckinAt, overlay == nil { showCheckin(); return }
        evaluatePolicy()
    }

    func togglePause() {
        guard var s = session else { return }
        let t = clock()
        if let p = s.pauseStart {
            s.pausedTotal += t.timeIntervalSince(p); s.pauseStart = nil; session = s
            log(.sessionResumed, ["after": "pause"])
        } else {
            s.pauseStart = t; s.pauses += 1; session = s
            log(.sessionPaused)
        }
    }

    func endSession() {
        guard var s = session else { return }
        let t = clock()
        s.awayStart = nil; s.awayIsLock = false   // an unclassified stretch isn't counted
        if let p = s.pauseStart { s.pausedTotal += t.timeIntervalSince(p); s.pauseStart = nil }
        if let b = s.breakStart { s.breakTotal += t.timeIntervalSince(b); s.breakStart = nil }
        let el = elapsed(s, at: t)
        let awayMin = s.awayIntervals.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 60
        let summary = SessionSummary(
            id: s.id, date: s.start, task: s.task, mode: s.mode.rawValue, plannedMinutes: s.planned,
            studiedMinutes: el, awayMinutes: min(awayMin, el), pauses: s.pauses,
            exitMinutes: s.exits.map { min(el, elapsed(s, at: $0)) }, checkins: s.checkins, interventions: s.interventions)
        session = s
        log(.sessionEnded, [
            "elapsed_minutes": .num(el, places: 2), "away_minutes": .num(summary.awayMinutes, places: 2),
            "interventions": .int(s.interventions.count), "checkins_answered": .int(s.checkins.filter { $0.rating != nil }.count),
        ])
        session = nil
        overlay = nil
        motion.stop()
        Notifications.shared.cancel([Notifications.refocusID, Notifications.breakOverID])
        simOffset = 0
        summaries.append(summary)
        SummaryStore.save(summaries)
        lastSummary = summary
        screen = .summary
    }

    /// Leaving the summary. Uploads now, so ratings made on the summary are in the file.
    func finishSummary(goTo tab: Int? = nil) {
        screen = .home
        lastSummary = nil
        uploadPending()
    }

    func rateSummary(helpful: String? = nil, tryNext: String? = nil) {
        guard var sum = lastSummary else { return }
        if let helpful {
            sum.helpful = helpful
            if let iv = sum.interventions.last {
                log(.interventionRated, ["intervention_id": .string(iv.id), "type": .string(iv.type.rawValue), "helpful": .string(helpful)],
                    sessionID: sum.id, condition: sum.mode)
            }
        }
        if let tryNext { sum.tryNext = tryNext }
        lastSummary = sum
        if let i = summaries.firstIndex(where: { $0.id == sum.id }) { summaries[i] = sum; SummaryStore.save(summaries) }
    }

    // MARK: Check-ins

    func showCheckin() {
        guard let f = features() else { return }
        let c = CheckIn(id: shortID("ci_"), atMinute: f.session_elapsed_minutes)
        session?.checkins.append(c)
        session?.nextCheckinAt = f.session_elapsed_minutes + Double(prefs.checkinEveryMinutes)
        // Snapshot is recorded BEFORE the prompt is shown, so the answer can't leak into its own features.
        log(.checkinShown, ["checkin_id": .string(c.id), "question_version": "focus-1to5-v1",
                            "feature_snapshot": f.snapshot, "snapshot_timestamp_utc": .string(LogEvent.iso.string(from: clock()))])
        overlay = .checkin(c)
    }

    func answerCheckin(_ c: CheckIn, rating: Int?, pulling: String?) {
        if let i = session?.checkins.firstIndex(where: { $0.id == c.id }) {
            session?.checkins[i].rating = rating
            session?.checkins[i].pulling = pulling
        }
        log(.checkinAnswered, ["checkin_id": .string(c.id), "rating": rating.map { .int($0) } ?? .null,
                               "skipped": .bool(rating == nil), "pulling": pulling.map { .string($0) } ?? .null])
        overlay = nil
    }

    // MARK: Interventions

    func evaluatePolicy() {
        guard let ctx = policyContext(), InterventionPolicy.blockers(ctx, prefs: prefs).isEmpty, let f = features() else { return }
        if estimator.estimate(f, sensitivity: prefs.sensitivity).fire {
            trigger(InterventionPolicy.chooseType(f, prefs: prefs), userInitiated: false)
        }
    }

    @discardableResult
    func trigger(_ type: InterventionType, userInitiated: Bool, delivery: String = "in_app", explanation: String? = nil) -> Intervention? {
        guard let f = features() else { return nil }
        let e = estimator.estimate(f, sensitivity: prefs.sensitivity)
        let iv = Intervention(id: shortID("iv_"), type: type, atMinute: f.session_elapsed_minutes, score: e.score,
                              explanation: explanation ?? (userInitiated ? "You asked for a hand." : InterventionPolicy.explanation(f)),
                              userInitiated: userInitiated, delivery: delivery, response: nil)
        session?.interventions.append(iv)
        if !userInitiated { session?.lastInterventionAt = f.session_elapsed_minutes }
        log(.interventionShown, [
            "intervention_id": .string(iv.id), "type": .string(type.rawValue), "user_initiated": .bool(userInitiated),
            "score": e.score.map { .num($0) } ?? .null, "threshold": .num(e.threshold), "rules_would_fire": .bool(e.rulesWouldFire),
            "model_version": .string(e.source), "policy_version": .string(InterventionPolicy.version),
            "delivery": .string(delivery), "explanation": .string(iv.explanation), "feature_snapshot": f.snapshot,
        ])
        overlay = .intervention(iv)
        return iv
    }

    func respond(_ iv: Intervention, _ r: InterventionResponse, nextStep: String = "") {
        if let i = session?.interventions.firstIndex(where: { $0.id == iv.id }) { session?.interventions[i].response = r }
        let step = nextStep.trimmingCharacters(in: .whitespacesAndNewlines)
        log(.interventionResponded, ["intervention_id": .string(iv.id), "type": .string(iv.type.rawValue),
                                     "response": .string(r.rawValue), "next_step_written": .bool(!step.isEmpty)])
        overlay = nil
        switch r {
        case .snooze: session?.snoozeUntil = elapsedNow + 15
        case .dismiss: break
        case .accept:
            if iv.type == .breakSuggestion { startBreak() }
            else {
                if !step.isEmpty { session?.nextStep = step }
                overlay = .resume(.afterRefocus)
            }
        }
    }

    func askForHand() { overlay = .hand }
    func closeOverlay() { overlay = nil }

    // MARK: Breaks

    func startBreak(minutes: Double = 5) {
        let t = clock()
        session?.breakStart = t
        session?.breakEnd = t.addingTimeInterval(minutes * 60)
        screen = .onBreak
        Notifications.shared.schedule(id: Notifications.breakOverID, title: "Break's over",
                                      body: "Ready when you are. Here's where you left off in \(session?.task ?? "your session").",
                                      after: minutes * 60)
    }

    func endBreak(early: Bool) {
        guard var s = session, let bs = s.breakStart else { return }
        let t = clock()
        s.breakTotal += t.timeIntervalSince(bs)
        s.breakStart = nil; s.breakEnd = nil
        s.lastBreakAt = elapsed(s, at: t)
        session = s
        Notifications.shared.cancel([Notifications.breakOverID])
        log(.sessionResumed, ["after": "guided_break", "break_seconds": .int(Int(t.timeIntervalSince(bs))), "ended_early": .bool(early)])
        screen = .active
        overlay = .resume(.afterBreak)
    }

    // MARK: App lifecycle (the main "sensing" signal on iOS)

    /// Time out of the app shorter than this, with no lock detected, counts as an app switch.
    static let shortSwitchSeconds: TimeInterval = 120
    /// Walking around while out of the app counts as away, even with the phone locked.
    static let walkingSteps = 30
    static let movingSecondsThreshold: TimeInterval = 60

    static func classifyReturn(seconds: TimeInterval, locked: Bool, motion m: MotionHistory.Summary) -> ReturnKind {
        if (m.steps ?? 0) >= walkingSteps || m.movingSeconds >= movingSecondsThreshold { return .onTheMove }
        if locked { return .phoneDown }
        if seconds < shortSwitchSeconds { return .appSwitch }
        return .assumedFocused
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isForeground = true
            appForegrounded()
            if session != nil { motion.start() }
            tick()
        case .background:
            isForeground = false
            appBackgrounded()
            motion.stop()
        default: break
        }
    }

    /// True when the screen has just turned off, i.e. the phone was locked or auto-locked rather
    /// than the student switching apps. The screen reports zero brightness once it's off.
    private func screenIsOff() -> Bool {
        #if targetEnvironment(simulator)
        return false   // the Simulator's brightness isn't meaningful
        #else
        let screen = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.screen }.first
        return (screen?.brightness ?? 1) <= 0
        #endif
    }

    /// Leaving the foreground. Nothing is counted yet: the stretch is classified when the student returns.
    private func appBackgrounded() {
        guard var s = session, s.awayStart == nil else { return }
        let t = clock()
        s.awayStart = t
        s.awayIsLock = screenIsOff()
        s.lockSource = s.awayIsLock ? "screen_off" : nil
        if !s.awayIsLock {
            beginLockWatch()
            // iOS will suspend the app, so the model can't run while away. Schedule one refocus
            // notification for 3 minutes from now, if the policy would allow one then.
            if screen == .active, s.pauseStart == nil, prefs.refocusOn, overlay == nil,
               let ctx = policyContext(elapsedOverride: elapsed(s, at: t) + 3),
               InterventionPolicy.blockers(ctx, prefs: prefs).isEmpty {
                let goal = s.goal.isEmpty ? s.task : s.goal
                Notifications.shared.schedule(id: Notifications.refocusID, title: "Ready to get back to \(s.task)?",
                                              body: "Your goal: \(goal)", after: 180)
                s.refocusNotificationScheduled = true
                s.refocusNotificationHandled = false
            }
        }
        session = s
        log(.appBackgrounded, ["screen_locked": .bool(s.awayIsLock), "refocus_notification_scheduled": .bool(s.refocusNotificationScheduled)])
    }

    /// Stay awake as long as iOS allows (~30 s) after leaving the app, checking for a lock. This
    /// catches "home screen, then lock" as well as locking from inside the app.
    private func beginLockWatch() {
        endLockWatch()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "lock-watch") { [weak self] in self?.endLockWatch() }
        lockPoll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            if !UIApplication.shared.isProtectedDataAvailable { self?.deviceLocked(source: "protected_data_poll") }
        }
    }

    private func endLockWatch() {
        lockPoll?.invalidate(); lockPoll = nil
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// The phone locked while we were out of the app: drop the refocus nudge. Whether the time
    /// counts is decided on return (walking around still counts).
    private func deviceLocked(source: String) {
        guard !isForeground, var s = session, s.awayStart != nil, !s.awayIsLock else { return }
        endLockWatch()
        s.awayIsLock = true
        s.lockSource = source
        if s.refocusNotificationScheduled {
            Notifications.shared.cancel([Notifications.refocusID])
            s.refocusNotificationScheduled = false
        }
        session = s
        log(.appBackgrounded, ["screen_locked": true, "reclassified": true, "lock_source": .string(source)])
    }

    private func appForegrounded() {
        endLockWatch()
        guard var s = session, let a = s.awayStart else { return }
        let t = clock()
        let locked = s.awayIsLock, lockSource = s.lockSource
        s.awayStart = nil; s.awayIsLock = false; s.lockSource = nil
        let scheduled = s.refocusNotificationScheduled
        s.refocusNotificationScheduled = false
        session = s
        returnPending = true   // hold the policy until this stretch is classified
        let gone = t.timeIntervalSince(a)
        let wallFrom = a.addingTimeInterval(-simOffset), wallTo = Date()

        Task { @MainActor in
            let m = await self.motionHistory.summary(from: wallFrom, to: wallTo)
            // Give a notification tap (didReceive) a moment to arrive first.
            try? await Task.sleep(nanoseconds: 700_000_000)
            self.returnPending = false
            guard self.session?.id == s.id else { return }
            let kind = Self.classifyReturn(seconds: gone, locked: locked, motion: m)
            if kind.countsAsAway {
                self.session?.exits.append(a)
                self.session?.awayIntervals.append((a, t))
            }
            self.log(.appForegrounded, [
                "away_seconds": .int(kind.countsAsAway ? Int(gone) : 0), "out_of_app_seconds": .int(Int(gone)),
                "classification": .string(kind.rawValue), "screen_locked": .bool(locked),
                "lock_source": lockSource.map { .string($0) } ?? .null,
                "motion_history_available": .bool(m.available), "steps": m.steps.map { .int($0) } ?? .null,
                "moving_seconds": .int(Int(m.movingSeconds)),
            ])

            let delivered = scheduled ? await Notifications.shared.wasDelivered(Notifications.refocusID) : false
            Notifications.shared.cancel([Notifications.refocusID])
            if delivered, self.session?.refocusNotificationHandled == false,
               let iv = self.trigger(.refocus, userInitiated: false, delivery: "local_notification") {
                // Delivered but the student came back on their own: record it, don't re-prompt.
                self.respond(iv, .dismiss)
                self.overlay = nil
            }
            if self.overlay == nil, self.screen == .active, self.session?.pauseStart == nil,
               gone >= Self.shortSwitchSeconds, (self.session?.mode ?? .timer) == .companion {
                let minutes = Int((gone / 60).rounded())
                if kind.countsAsAway {
                    self.overlay = .resume(.afterAway(minutes: minutes))
                } else {
                    self.overlay = .onTrack(minutesOut: minutes)
                    self.log(.onTrackShown, ["classification": .string(kind.rawValue), "out_of_app_seconds": .int(Int(gone)),
                                             "remaining_minutes": .int(self.remainingSeconds / 60)])
                }
            }
            self.tick()
        }
    }

    /// Answer to "Are you on track to meet your goal?" after a stretch that wasn't counted as away.
    func answerOnTrack(_ answer: OnTrackAnswer) {
        log(.onTrackAnswered, ["answer": .string(answer.rawValue), "remaining_minutes": .int(remainingSeconds / 60)])
        overlay = nil
        if answer == .behind {
            trigger(.refocus, userInitiated: true, delivery: "on_track_check", explanation: "You said you're behind on your goal.")
        }
    }

    private func notificationOpened(_ id: String) {
        guard session != nil else { return }
        if id == Notifications.breakOverID, screen == .onBreak { endBreak(early: false) }
        if id == Notifications.refocusID {
            session?.refocusNotificationHandled = true
            trigger(.refocus, userInitiated: false, delivery: "local_notification")
        }
    }

    private func recordPickup(simulated: Bool) {
        guard screen == .active, session?.pauseStart == nil else { return }
        session?.pickups.append(clock())
        log(.deviceMotion, ["pickup": true, "simulated": .bool(simulated)])
        evaluatePolicy()
    }

    // MARK: Data

    func uploadPending() {
        pendingUploads = logger.pendingFiles().count - (session == nil ? 0 : 1)
        guard LogUploader.isConfigured else { uploadStatus = .notConfigured; return }
        uploadStatus = .uploading
        Task { @MainActor in
            do { _ = try await self.uploader.uploadPending(); self.uploadStatus = .idle }
            catch { self.uploadStatus = .failed(error.localizedDescription) }
            self.pendingUploads = max(0, self.logger.pendingFiles().count - (self.session == nil ? 0 : 1))
        }
    }

    func exportURL() -> URL? { logger.exportAll() }

    func deleteAllData() {
        logger.deleteAll()
        summaries = []
        SummaryStore.save([])
        pendingUploads = 0
    }

    // MARK: Demo controls (DEBUG builds only, surfaced in the session screen's menu)

    private func ensureWarm() {
        guard let s = session else { return }
        let el = elapsed(s, at: clock())
        if el < InterventionPolicy.warmupMinutes { simOffset += (InterventionPolicy.warmupMinutes - el) * 60 }
    }

    func demoQuickExits() {
        guard session != nil, screen == .active else { return }
        ensureWarm()
        let t = clock()
        for back in [3.2, 1.9, 0.8] {
            let at = t.addingTimeInterval(-back * 60)
            session?.exits.append(at)
            session?.awayIntervals.append((at, at.addingTimeInterval(36)))
        }
        log(.appBackgrounded, ["simulated": true, "count": 3])
        now = clock(); evaluatePolicy()
    }

    func demoLongStretch() {
        guard let s = session, screen == .active else { return }
        ensureWarm()
        session?.lastBreakAt = elapsed(s, at: clock()) - 50
        recordPickup(simulated: true)
    }

    func demoPickup() { recordPickup(simulated: true) }
    func demoSkipAhead() { simOffset += 300; tick() }
    func demoCheckinNow() { if overlay == nil, screen == .active { showCheckin() } }
    func demoToggleModel() { estimator.modelEnabled.toggle() }
}
