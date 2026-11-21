import SwiftUI

/// End-of-session reflection.
struct SummaryView: View {
    @Environment(SessionEngine.self) private var engine

    var body: some View {
        if let m = engine.lastSummary {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(text: "Session complete", color: .ffTeal).padding(.top, 10)
                    Text("Nice work.").font(.largeTitle.bold()).padding(.bottom, 6)

                    Card {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Focused time").font(.subheadline).foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("\(Int(m.focusedMinutes.rounded())) min").font(.system(size: 40, weight: .heavy))
                                Text("of \(Int(m.studiedMinutes.rounded())) min studied").foregroundStyle(.secondary)
                            }
                            Text("Focus check-ins over this session").font(.footnote).foregroundStyle(.secondary).padding(.top, 6)
                            let ratings = m.checkins.compactMap(\.rating)
                            if ratings.isEmpty {
                                Text("No check-ins answered this time.").font(.footnote).foregroundStyle(.secondary)
                            } else {
                                HStack(alignment: .bottom, spacing: 8) {
                                    ForEach(Array(ratings.enumerated()), id: \.offset) { _, r in
                                        RoundedRectangle(cornerRadius: 7).fill(r >= 3 ? Color.ffTeal : Color.ffOrange)
                                            .frame(height: CGFloat(r) * 14)
                                    }
                                }
                                .frame(height: 72, alignment: .bottom)
                            }
                        }
                    }

                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("When drift happened").font(.subheadline.weight(.semibold))
                            DriftTimeline(summary: m)
                        }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        stat("\(m.pauses)", "Pauses")
                        stat("\(m.exitMinutes.count)", "Times left app")
                        stat(m.averageCheckin.map { String(format: "%.1f / 5", $0) } ?? "–", "Avg check-in")
                        stat("\(m.interventions.filter { $0.response == .accept }.count) of \(m.interventions.count)", "Suggestions taken")
                    }

                    if let last = m.interventions.last {
                        Card {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Was the \(last.type == .breakSuggestion ? "break suggestion" : "refocus nudge") helpful?").font(.body.weight(.semibold))
                                HStack(spacing: 8) {
                                    ForEach(["Yes", "Somewhat", "No"], id: \.self) { v in
                                        Chip(label: v, selected: m.helpful == v) { engine.rateSummary(helpful: v) }
                                    }
                                }
                            }
                        }
                    }

                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("One thing to try next session").font(.body.weight(.semibold))
                            FlowLayout {
                                ForEach(["Phone face-down", "Break at 40 min", "Shorter session", "Clearer goal"], id: \.self) { v in
                                    Chip(label: v, selected: m.tryNext == v, compact: true) { engine.rateSummary(tryNext: v) }
                                }
                            }
                        }
                    }

                    Button("Done") { engine.finishSummary() }.buttonStyle(PrimaryButtonStyle()).padding(.top, 6)
                    Button("View dashboard") {
                        engine.finishSummary()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { NotificationCenter.default.post(name: .ffShowDashboard, object: nil) }
                    }
                    .font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .padding(.horizontal, 24)
            }
            .background(Color.ffBackground)
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        Card(padding: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(v).font(.title3.bold())
                Text(l).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}

/// Session timeline: app exits, interventions, and check-ins.
struct DriftTimeline: View {
    let summary: SessionSummary

    var body: some View {
        let total = max(summary.studiedMinutes, 1)
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 9).fill(Color(.systemFill))
                    ForEach(Array(summary.exitMinutes.enumerated()), id: \.offset) { _, x in mark(x / total, g.size.width, .gray, 22) }
                    ForEach(summary.interventions) { iv in mark(iv.atMinute / total, g.size.width, iv.type == .breakSuggestion ? .ffOrange : .ffIndigo, 22) }
                    ForEach(summary.checkins.filter { $0.rating != nil }) { c in mark(c.atMinute / total, g.size.width, (c.rating ?? 0) >= 3 ? .ffTeal : .ffRed, 10) }
                }
            }
            .frame(height: 34)
            FlowLayout(spacing: 12) {
                legend(.gray, "Left app"); legend(.ffIndigo, "Refocus"); legend(.ffOrange, "Break")
                legend(.ffTeal, "Check-in ≥3"); legend(.ffRed, "Check-in ≤2")
            }
        }
    }

    private func mark(_ frac: Double, _ width: CGFloat, _ color: Color, _ h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: h)
            .offset(x: max(0, min(width - 4, CGFloat(frac) * width - 2)))
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) { RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 8, height: 8); Text(t) }
            .font(.caption2).foregroundStyle(.secondary)
    }
}
