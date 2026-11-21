import Charts
import SwiftUI

/// Study habits from this phone's own sessions.
struct DashboardView: View {
    @Environment(SessionEngine.self) private var engine

    private struct Day: Identifiable { let id: Date; let label: String; let minutes: Double; let isToday: Bool }
    private struct Bucket: Identifiable { let id: String; let share: Double }

    private var week: [Day] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let f = DateFormatter(); f.dateFormat = "EEEEE"
        return (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: today)!
            let mins = engine.summaries.filter { cal.isDate($0.date, inSameDayAs: d) }.reduce(0) { $0 + $1.focusedMinutes }
            return Day(id: d, label: f.string(from: d), minutes: mins, isToday: back == 0)
        }
    }

    /// Share of all drift signals (app exits + check-ins ≤2) by minutes into a session.
    private var driftBuckets: [Bucket] {
        let edges: [(String, ClosedRange<Double>)] = [("0–15", 0...15), ("15–30", 15.0001...30), ("30–45", 30.0001...45), ("45+", 45.0001...10_000)]
        var minutes: [Double] = []
        for s in engine.summaries {
            minutes += s.exitMinutes
            minutes += s.checkins.filter { ($0.rating ?? 5) <= 2 }.map(\.atMinute)
        }
        let total = Double(max(minutes.count, 1))
        return edges.map { name, r in Bucket(id: name, share: Double(minutes.filter { r.contains($0) }.count) / total) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if engine.summaries.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("No sessions yet").font(.headline)
                                Text("Finish a study session and your focus trends will show up here.").foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        weekCard
                        driftCard
                        insight
                        interventionsCard
                    }
                    Text("Estimates are guesses, not measurements of attention.")
                        .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 4)
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            .background(Color.ffBackground)
            .navigationTitle("Dashboard")
        }
    }

    private var weekCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Focused minutes this week").font(.headline)
                    Spacer()
                    Text("\(Int(week.reduce(0) { $0 + $1.minutes }.rounded())) min").font(.subheadline).foregroundStyle(.secondary)
                }
                Chart(week) { d in
                    BarMark(x: .value("Day", d.id, unit: .day), y: .value("Minutes", d.minutes))
                        .foregroundStyle(d.isToday ? Color.ffIndigo : Color.ffIndigo.opacity(0.3))
                        .cornerRadius(6)
                }
                .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                .frame(height: 140)
            }
        }
    }

    private var driftCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("When drift happens").font(.headline)
                Text("Share of app exits and low check-ins, by minutes into a session").font(.footnote).foregroundStyle(.secondary)
                ForEach(driftBuckets) { b in
                    HStack(spacing: 10) {
                        Text(b.id).font(.footnote).foregroundStyle(.secondary).frame(width: 46, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color(.systemFill))
                                Capsule().fill(Color.ffOrange).frame(width: g.size.width * b.share)
                            }
                        }
                        .frame(height: 12)
                        Text("\(Int((b.share * 100).rounded()))%").font(.footnote.bold()).frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
    }

    @ViewBuilder private var insight: some View {
        if let peak = driftBuckets.max(by: { $0.share < $1.share }), peak.share > 0 {
            Text("**Pattern:** most of your drift happens \(peak.id == "45+" ? "after 45" : peak.id) minutes into a session. Consider planning a break just before then.")
                .font(.subheadline)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.ffIndigo.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private var interventionsCard: some View {
        let all = engine.summaries.flatMap { s in s.interventions.map { (s, $0) } }
        return Card {
            VStack(alignment: .leading, spacing: 0) {
                Text("Which interventions help").font(.headline).padding(.bottom, 6)
                ForEach([InterventionType.breakSuggestion, .refocus], id: \.self) { type in
                    let ivs = all.filter { $0.1.type == type }
                    let taken = ivs.filter { $0.1.response == .accept }.count
                    let rated = engine.summaries.filter { $0.interventions.last?.type == type && $0.helpful != nil }
                    let helpful = rated.filter { $0.helpful != "No" }.count
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(type == .breakSuggestion ? "Break suggestions" : "Refocus nudges").bold()
                                .foregroundStyle(type == .breakSuggestion ? Color.ffOrange : Color.ffIndigo)
                            Text("\(ivs.count) shown · \(taken) taken").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(rated.isEmpty ? "–" : "\(Int(Double(helpful) / Double(rated.count) * 100))%").bold()
                            Text("rated helpful").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 10)
                    if type == .breakSuggestion { Divider() }
                }
            }
        }
    }
}
