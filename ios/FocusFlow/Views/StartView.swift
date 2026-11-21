import SwiftUI

struct StartView: View {
    @Environment(SessionEngine.self) private var engine
    var openPreferences: () -> Void
    @State private var task = ""
    @State private var goal = ""
    @State private var customMinutes = 90

    private var todaySummaries: [SessionSummary] { engine.summaries.filter { Calendar.current.isDateInToday($0.date) } }

    var body: some View {
        @Bindable var prefs = engine.prefs
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image("Logo").resizable().frame(width: 32, height: 32).accessibilityHidden(true)
                    Text("\(greeting), \(prefs.participantID ?? "")").foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)
                Text("New study session").font(.largeTitle.bold()).padding(.bottom, 14)

                todayCard

                label("What are you studying?")
                TextField("e.g. Ubicomp readings", text: $task)
                    .padding(13).background(Color.ffCard, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator).opacity(0.5)))

                label("Goal for this session")
                TextField("What does done look like?", text: $goal, axis: .vertical)
                    .lineLimit(2...3)
                    .padding(13).background(Color.ffCard, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color(.separator).opacity(0.5)))

                label("Planned length")
                HStack(spacing: 8) {
                    ForEach([25, 45, 60], id: \.self) { m in
                        Chip(label: "\(m) min", selected: prefs.plannedMinutes == m) { prefs.plannedMinutes = m }
                    }
                    Menu {
                        ForEach([10, 15, 30, 75, 90, 120], id: \.self) { m in Button("\(m) min") { prefs.plannedMinutes = m } }
                    } label: {
                        Chip(label: [25, 45, 60].contains(prefs.plannedMinutes) ? "Custom" : "\(prefs.plannedMinutes) min",
                             selected: ![25, 45, 60].contains(prefs.plannedMinutes)) {}
                            .allowsHitTesting(false)
                    }
                }

                label("Mode")
                Picker("Mode", selection: $prefs.mode) {
                    Text("Companion").tag(StudyMode.companion)
                    Text("Timer only").tag(StudyMode.timer)
                }
                .pickerStyle(.segmented)
                Text(prefs.mode == .companion
                     ? "Companion mode offers check-ins, break suggestions, and refocus nudges. You can snooze or dismiss any of them."
                     : "Timer-only mode is the study's comparison condition: same check-ins, no suggestions.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)

                Card {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Focus check-ins").font(.body.weight(.semibold))
                            Text("About every \(prefs.checkinEveryMinutes) min").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Edit", action: openPreferences).font(.body.weight(.semibold))
                    }
                }
                .padding(.top, 16)

                Button("Start session") {
                    let t = task.trimmingCharacters(in: .whitespaces), g = goal.trimmingCharacters(in: .whitespacesAndNewlines)
                    prefs.lastTask = t; prefs.lastGoal = g
                    engine.startSession(task: t, goal: g)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(task.trimmingCharacters(in: .whitespaces).isEmpty)
                .padding(.top, 22)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.ffBackground)
        .onAppear {
            if task.isEmpty { task = engine.prefs.lastTask }
            if goal.isEmpty { goal = engine.prefs.lastGoal }
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "Good morning" : h < 17 ? "Good afternoon" : "Good evening"
    }

    private var todayCard: some View {
        let mins = Int(todaySummaries.reduce(0) { $0 + $1.focusedMinutes }.rounded())
        let avgs = todaySummaries.compactMap(\.averageCheckin)
        let avg = avgs.isEmpty ? "–" : String(format: "%.1f", avgs.reduce(0, +) / Double(avgs.count))
        return HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                Text("TODAY").font(.caption.weight(.semibold)).opacity(0.8)
                Text("\(mins / 60)h \(mins % 60)m focused").font(.title3.weight(.heavy))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(todaySummaries.count) session\(todaySummaries.count == 1 ? "" : "s")").font(.caption.weight(.semibold)).opacity(0.8)
                Text("Avg focus \(avg)/5").font(.subheadline.weight(.bold))
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(Color.ffIndigo, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func label(_ s: String) -> some View {
        Text(s).font(.body.weight(.semibold)).padding(.top, 18).padding(.bottom, 8)
    }
}
