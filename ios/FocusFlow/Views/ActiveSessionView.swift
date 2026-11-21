import SwiftUI

struct ActiveSessionView: View {
    @Environment(SessionEngine.self) private var engine

    var body: some View {
        if let s = engine.session {
            ScrollView {
                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        #if DEBUG
                        DemoMenu()
                        #endif
                    }
                    .frame(height: 28)

                    Text(s.task).font(.headline)
                    StatusPill().padding(.top, 8)

                    ring(s).padding(.vertical, 18)

                    if !s.goal.isEmpty {
                        Text("Goal: \(s.goal)").font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).padding(.horizontal, 8).padding(.bottom, 12)
                    }

                    HStack(spacing: 9) {
                        tile("\(s.pauses)", "Pauses")
                        tile("\(s.exits.count)", "Left app")
                        tile("\(s.checkins.filter { $0.rating != nil }.count)", "Check-ins")
                    }

                    HStack(spacing: 10) {
                        Button(s.pauseStart == nil ? "Pause" : "Resume") { engine.togglePause() }
                            .buttonStyle(GhostButtonStyle())
                        Button("End session") { engine.endSession() }
                            .font(.body.weight(.semibold)).foregroundStyle(Color.ffRed).frame(maxWidth: .infinity)
                    }
                    .padding(.top, 14)

                    if s.mode == .companion {
                        Button { engine.askForHand() } label: {
                            Text("I could use a hand").font(.body.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 15)
                                .foregroundStyle(Color.ffIndigo)
                                .background(Color.ffIndigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 10)
                    }

                    Text(footer(s)).font(.footnote).foregroundStyle(.secondary).padding(.top, 14)
                }
                .padding(.horizontal, 24)
            }
            .background(Color.ffBackground)
        }
    }

    private func ring(_ s: ActiveSession) -> some View {
        let remaining = engine.remainingSeconds
        let frac = Double(remaining) / Double(s.planned * 60)
        return ZStack {
            Circle().stroke(Color(.systemFill), lineWidth: 15)
            Circle().trim(from: 0, to: frac)
                .stroke(Color.ffIndigo, style: StrokeStyle(lineWidth: 15, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: frac)
            VStack(spacing: 2) {
                Text(mmss(remaining)).font(.system(size: 54, weight: .light)).monospacedDigit()
                Text("of \(s.planned):00").foregroundStyle(.secondary)
            }
        }
        .frame(width: 260, height: 260)
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold())
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 11)
        .background(Color.ffCard, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator).opacity(0.35)))
    }

    private func footer(_ s: ActiveSession) -> String {
        let next = max(1, Int((s.nextCheckinAt - engine.elapsedNow).rounded(.up)))
        return s.mode == .companion ? "Companion on · next check-in in about \(next) min" : "Timer only · check-in in about \(next) min"
    }
}

/// Focused / Maybe drifting / Might need support, from the live estimate.
struct StatusPill: View {
    @Environment(SessionEngine.self) private var engine

    var body: some View {
        let (text, color) = state
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(color)
        .padding(.vertical, 5).padding(.horizontal, 14)
        .background(color.opacity(0.13), in: Capsule())
        .animation(.easeInOut, value: text)
    }

    private var state: (String, Color) {
        guard let s = engine.session else { return ("", .clear) }
        if s.pauseStart != nil { return ("Paused", .secondary) }
        if s.mode == .timer { return ("Timer running", .ffTeal) }
        guard let e = engine.currentEstimate else { return ("Focused", .ffTeal) }
        let score = e.score ?? (e.fire ? 1 : 0)
        let t = e.score == nil ? 0.5 : e.threshold
        if score >= t { return ("Might need support", .ffOrange) }
        if score >= t - 0.2 { return ("Maybe drifting", .ffAmber) }
        return ("Focused", .ffTeal)
    }
}

#if DEBUG
/// Demo controls for presenting on a device or the Simulator. Not compiled into release builds.
struct DemoMenu: View {
    @Environment(SessionEngine.self) private var engine
    @State private var showInspector = false

    var body: some View {
        Menu {
            Button("Simulate 3 quick exits", systemImage: "arrow.up.forward.app") { engine.demoQuickExits() }
            Button("Simulate 50 min without a break", systemImage: "hourglass") { engine.demoLongStretch() }
            Button("Pick up phone", systemImage: "iphone.radiowaves.left.and.right") { engine.demoPickup() }
            Button("Skip ahead 5 min", systemImage: "forward") { engine.demoSkipAhead() }
            Button("Check-in now", systemImage: "checklist") { engine.demoCheckinNow() }
            Divider()
            Button(engine.estimator.modelEnabled ? "Make model unavailable (use rules)" : "Make model available",
                   systemImage: "cpu") { engine.demoToggleModel() }
            Button("Show model inspector", systemImage: "waveform.path.ecg") { showInspector = true }
        } label: {
            Label("Demo", systemImage: "wand.and.stars").font(.footnote.weight(.semibold))
        }
        .sheet(isPresented: $showInspector) { ModelInspector().presentationDetents([.medium, .large]) }
    }
}

/// Live features, score, rules baseline, and policy state.
struct ModelInspector: View {
    @Environment(SessionEngine.self) private var engine

    var body: some View {
        NavigationStack {
            List {
                if let f = engine.features() {
                    Section("Features (last 5 min)") {
                        row("session_elapsed_minutes", String(format: "%.1f", f.session_elapsed_minutes))
                        row("background_events_last_5m", "\(f.background_events_last_5m)")
                        row("background_seconds_last_5m", "\(f.background_seconds_last_5m)")
                        row("minutes_since_last_break", String(format: "%.1f", f.minutes_since_last_break))
                        row("pickups_last_5m", "\(f.pickups_last_5m)\(engine.motionAvailable ? "" : " (no motion sensor)")")
                        row("previous_checkin", f.previous_checkin.map(String.init) ?? "—")
                    }
                }
                if let e = engine.currentEstimate {
                    Section("Estimate") {
                        row("Deciding with", e.source)
                        row("Score", e.score.map { String(format: "%.2f", $0) } ?? "unavailable")
                        row("Threshold", e.score == nil ? "—" : String(format: "%.2f", e.threshold))
                        row("Rules baseline", e.rulesWouldFire ? "would fire" : "quiet")
                        row("Wants to step in", e.fire ? "yes" : "no")
                    }
                }
                Section("Policy") {
                    let b = engine.currentBlockers
                    Text(b.isEmpty ? "Clear to intervene" : "Holding: " + b.joined(separator: ", "))
                }
            }
            .font(.subheadline)
            .navigationTitle("Model inspector")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).font(.caption.monospaced()).foregroundStyle(.secondary); Spacer(); Text(v).bold().monospacedDigit() }
    }
}
#endif
