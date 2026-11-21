import SwiftUI

/// Consent and study ID. No names or emails are collected.
struct OnboardingView: View {
    @Environment(SessionEngine.self) private var engine
    @State private var studyID = ""
    @State private var agreed = false

    private var validID: Bool {
        studyID.range(of: #"^(FF-\d{4}|TEAM-\d{2})$"#, options: .regularExpression) != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image("Logo").resizable().frame(width: 72, height: 72)
                    .accessibilityLabel("FocusFlow logo").padding(.top, 30)
                Text("Welcome to FocusFlow").font(.largeTitle.bold())
                Text("A study companion that notices when you might be drifting and offers a break or a nudge back. You can always snooze or dismiss it.")
                    .foregroundStyle(.secondary)

                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Eyebrow(text: "What FocusFlow records")
                        bullet("clock", "Session timing, pauses, and breaks")
                        bullet("arrow.up.forward.app", "When you leave FocusFlow and come back. It never sees which app you opened.")
                        bullet("iphone.radiowaves.left.and.right", "Whether the phone is picked up (motion only)")
                        bullet("hand.tap", "Your check-in answers and suggestion responses")
                        Divider()
                        Eyebrow(text: "What it never records")
                        bullet("xmark.circle", "What you type, your location, contacts, or other apps")
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Study ID").font(.headline)
                        TextField("FF-0427", text: $studyID)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(.title3.monospaced())
                            .padding(12)
                            .background(Color.ffBackground, in: RoundedRectangle(cornerRadius: 12))
                        Text("Use the ID the study team gave you (FF-#### or TEAM-##). Your name is never stored.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: $agreed) {
                    Text("I agree to take part. De-identified logs may be uploaded for the study, and I can export or delete my data at any time in Preferences.")
                        .font(.subheadline)
                }
                .tint(.ffIndigo)

                Button("Continue") {
                    engine.prefs.participantID = studyID
                    engine.prefs.consented = true
                    Notifications.shared.requestPermission()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(!(validID && agreed))
            }
            .padding(24)
        }
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).frame(width: 22).foregroundStyle(Color.ffIndigo)
            Text(text).font(.subheadline)
        }
    }
}
