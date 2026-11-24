import SwiftUI

/// Draws the current prompt over the screen: centered cards for interventions and resume,
/// bottom sheets for the check-in and "I could use a hand".
struct OverlayHost: View {
    @Environment(SessionEngine.self) private var engine
    let overlay: Overlay

    var body: some View {
        ZStack(alignment: isSheet ? .bottom : .center) {
            Color.black.opacity(0.42).ignoresSafeArea()
                .onTapGesture { if case .hand = overlay { engine.closeOverlay() } }
            Group {
                switch overlay {
                case .checkin(let c): CheckInSheet(checkin: c)
                case .intervention(let iv): InterventionCard(iv: iv)
                case .resume(let r): ResumeCard(reason: r)
                case .onTrack(let m): OnTrackCard(minutesOut: m)
                case .hand: HandSheet()
                }
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var isSheet: Bool {
        switch overlay { case .checkin, .hand: return true; default: return false }
    }
}

private struct SheetContainer<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Capsule().fill(Color(.systemFill)).frame(width: 38, height: 5).frame(maxWidth: .infinity).padding(.bottom, 14)
            content
        }
        .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 30)
        .background(Color(.systemBackground), in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26, style: .continuous))
        .ignoresSafeArea(edges: .bottom)
    }
}

private struct CardContainer<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 18)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(22)
    }
}

struct CheckInSheet: View {
    @Environment(SessionEngine.self) private var engine
    let checkin: CheckIn
    @State private var rating: Int?
    @State private var pulling = "Nothing"

    var body: some View {
        SheetContainer {
            Eyebrow(text: "Quick check-in", color: .ffIndigo)
            Text("How focused are you right now?").font(.title2.weight(.heavy)).padding(.top, 4).padding(.bottom, 14)
            HStack(spacing: 8) {
                ForEach(1...5, id: \.self) { n in
                    Button { rating = n } label: {
                        Text("\(n)").font(.title3.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(rating == n ? .white : .primary)
                            .background(rating == n ? Color.ffIndigo : Color.ffCard, in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(rating == n ? Color.ffIndigo : Color(.separator).opacity(0.5)))
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack { Text("Drifting"); Spacer(); Text("Locked in") }.font(.footnote).foregroundStyle(.secondary).padding(.top, 6)
            (Text("Anything pulling at your attention? ").font(.body.weight(.semibold)) + Text("(optional)").foregroundStyle(.secondary))
                .padding(.top, 16).padding(.bottom, 8)
            FlowLayout {
                ForEach(["Nothing", "My phone", "Tired", "Stuck"], id: \.self) { v in
                    Chip(label: v, selected: pulling == v, compact: true) { pulling = v }
                }
            }
            Button("Submit") { engine.answerCheckin(checkin, rating: rating, pulling: pulling) }
                .buttonStyle(PrimaryButtonStyle()).disabled(rating == nil).padding(.top, 18)
            Button("Skip this one") { engine.answerCheckin(checkin, rating: nil, pulling: nil) }
                .font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 12)
            Text("Takes about 5 seconds. Your answers help FocusFlow learn when to step in.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 10)
        }
    }
}

struct InterventionCard: View {
    @Environment(SessionEngine.self) private var engine
    let iv: Intervention
    @State private var nextStep = ""

    var body: some View {
        CardContainer {
            if iv.type == .breakSuggestion {
                PromptIcon(systemName: "cup.and.saucer.fill", tint: .ffOrange).padding(.bottom, 12)
                Text("Time for a 5-minute break?").font(.title2.bold()).multilineTextAlignment(.center)
                Text("A short break now can make the next \(max(5, (engine.session?.planned ?? 45) - Int(engine.elapsedNow))) minutes easier.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 6).padding(.bottom, 14)
                why
                Button("Take a 5-min break") { engine.respond(iv, .accept) }.buttonStyle(PrimaryButtonStyle())
            } else {
                PromptIcon(systemName: "scope", tint: .ffIndigo).padding(.bottom, 12)
                Text("Want to get back to it?").font(.title2.bold()).padding(.bottom, 12)
                why
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: "Your goal", color: .ffIndigo)
                    Text(goal).font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background(Color.ffIndigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 10)
                TextField("Your next small step, e.g. read section 3", text: $nextStep, axis: .vertical)
                    .lineLimit(1...3).padding(12)
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator).opacity(0.6)))
                    .padding(.bottom, 10)
                Button("Back to it") { engine.respond(iv, .accept, nextStep: nextStep) }.buttonStyle(PrimaryButtonStyle())
            }
            HStack(spacing: 9) {
                Button("Snooze 15 min") { engine.respond(iv, .snooze) }.buttonStyle(GhostButtonStyle())
                Button("Dismiss") { engine.respond(iv, .dismiss) }.buttonStyle(GhostButtonStyle())
            }
            .padding(.top, 9)
            if !iv.userInitiated {
                Text("The next suggestion won't appear for at least \(engine.prefs.cooldownMinutes) min.")
                    .font(.caption).foregroundStyle(.secondary).padding(.top, 10)
            }
        }
    }

    private var goal: String {
        guard let s = engine.session else { return "" }
        return s.goal.isEmpty ? s.task : s.goal
    }

    private var why: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(text: "Why you are seeing this")
            Text(iv.explanation).font(.subheadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(Color.ffBackground, in: RoundedRectangle(cornerRadius: 14))
        .padding(.bottom, 14)
    }
}

struct ResumeCard: View {
    @Environment(SessionEngine.self) private var engine
    let reason: ResumeReason

    var body: some View {
        CardContainer {
            PromptIcon(systemName: "arrow.uturn.backward", tint: .ffTeal).padding(.bottom, 12)
            Text(title).font(.title2.bold()).multilineTextAlignment(.center)
            Text("Here's where you left off.").foregroundStyle(.secondary).padding(.top, 4).padding(.bottom, 14)
            if let s = engine.session {
                box("Working on", s.task, tint: .secondary, bg: Color.ffBackground)
                box(s.nextStep.isEmpty ? "Your goal" : "Your next step", s.nextStep.isEmpty ? (s.goal.isEmpty ? "Keep going" : s.goal) : s.nextStep,
                    tint: .ffIndigo, bg: Color.ffIndigo.opacity(0.1))
            }
            Button("Resume") { engine.closeOverlay() }.buttonStyle(PrimaryButtonStyle()).padding(.top, 4)
        }
    }

    private var title: String {
        switch reason {
        case .afterBreak: return "Welcome back."
        case .afterRefocus: return "Got it. Back to it."
        case .afterAway(let m): return "Welcome back. You were away \(m) min."
        }
    }

    private func box(_ label: String, _ value: String, tint: Color, bg: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Eyebrow(text: label, color: tint)
            Text(value).font(.body.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
        .background(bg, in: RoundedRectangle(cornerRadius: 14))
        .padding(.bottom, 10)
    }
}

/// Shown on return after time out of the app that wasn't counted as away (phone down, or
/// assumed focused): a quick self-report instead of guessing.
struct OnTrackCard: View {
    @Environment(SessionEngine.self) private var engine
    let minutesOut: Int

    var body: some View {
        CardContainer {
            PromptIcon(systemName: "flag.checkered", tint: .ffTeal).padding(.bottom, 12)
            Text("Welcome back.").font(.title2.bold()).multilineTextAlignment(.center)
            Text("Are you on track to meet your goal in the \(max(1, engine.remainingSeconds / 60)) min left?")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 4).padding(.bottom, 14)
            if let s = engine.session {
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: "Your goal", color: .ffIndigo)
                    Text(s.goal.isEmpty ? s.task : s.goal).font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                .background(Color.ffIndigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 14)
            }
            Button("Yes, on track") { engine.answerOnTrack(.onTrack) }.buttonStyle(PrimaryButtonStyle())
            HStack(spacing: 9) {
                Button("Not sure") { engine.answerOnTrack(.notSure) }.buttonStyle(GhostButtonStyle())
                Button("I'm behind") { engine.answerOnTrack(.behind) }.buttonStyle(GhostButtonStyle())
            }
            .padding(.top, 9)
        }
    }
}

struct HandSheet: View {
    @Environment(SessionEngine.self) private var engine
    var body: some View {
        SheetContainer {
            PromptIcon(systemName: "hand.raised.fill", tint: .ffIndigo).frame(maxWidth: .infinity)
            Text("What would help?").font(.title2.weight(.heavy)).frame(maxWidth: .infinity).padding(.vertical, 12)
            Button("Take a short break") { engine.trigger(.breakSuggestion, userInitiated: true) }
                .buttonStyle(PrimaryButtonStyle()).disabled(!engine.prefs.breaksOn)
            Button("Help me refocus") { engine.trigger(.refocus, userInitiated: true) }
                .buttonStyle(GhostButtonStyle()).padding(.top, 9)
            Button("Never mind") { engine.closeOverlay() }
                .font(.body.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 12)
        }
    }
}
