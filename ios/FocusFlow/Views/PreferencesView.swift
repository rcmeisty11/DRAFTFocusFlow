import SwiftUI

struct PreferencesView: View {
    @Environment(SessionEngine.self) private var engine
    @State private var confirmDelete = false
    @State private var exportURL: URL?

    var body: some View {
        @Bindable var prefs = engine.prefs
        NavigationStack {
            Form {
                Section {
                    Picker("How proactive", selection: $prefs.sensitivity) {
                        ForEach(Sensitivity.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } header: { Text("How proactive") } footer: {
                    Text("\(prefs.sensitivity.blurb) Preferences shape the suggestions, and predictions never override them.")
                }

                Section("Interventions") {
                    Toggle(isOn: $prefs.breaksOn) { labeled("Break suggestions", "Guided 5-minute break, then a resume card") }
                    Toggle(isOn: $prefs.refocusOn) { labeled("Refocus nudges", "Restates your goal and asks for a next step") }
                    Toggle(isOn: $prefs.quietPeriod) { labeled("Quiet period", "No suggestions until you turn this off") }
                    Picker("Minimum time between suggestions", selection: $prefs.cooldownMinutes) {
                        ForEach([15, 20, 30], id: \.self) { Text("\($0) min").tag($0) }
                    }
                }

                Section("Focus check-ins") {
                    Picker("Ask about every", selection: $prefs.checkinEveryMinutes) {
                        ForEach([10, 15, 20], id: \.self) { Text("\($0) min").tag($0) }
                    }
                }

                Section {
                    LabeledContent("Study ID", value: prefs.participantID ?? "–")
                    LabeledContent("Upload", value: uploadText)
                    if LogUploader.isConfigured {
                        Button("Upload now") { engine.uploadPending() }
                            .disabled(engine.uploadStatus == .uploading)
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) { Label("Share exported JSONL", systemImage: "square.and.arrow.up") }
                    } else {
                        Button("Export my data (JSONL)") { exportURL = engine.exportURL() }
                    }
                    Button("Delete all my data", role: .destructive) { confirmDelete = true }
                } header: { Text("Your data") } footer: {
                    Text("FocusFlow records session timing, leaving and returning, phone pickups, and your check-ins. It never records what you type or which other apps you use.")
                }
            }
            .navigationTitle("Preferences")
            .confirmationDialog("Delete all FocusFlow data on this phone?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) { engine.deleteAllData(); exportURL = nil }
            } message: {
                Text("Sessions already uploaded for the study can be removed by the study team on request, using your study ID.")
            }
        }
    }

    private var uploadText: String {
        switch engine.uploadStatus {
        case .notConfigured: return "Off (no Firebase config)"
        case .uploading: return "Uploading…"
        case .failed: return "Failed, will retry"
        case .idle: return engine.pendingUploads == 0 ? "Up to date" : "\(engine.pendingUploads) waiting"
        }
    }

    private func labeled(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(sub).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
