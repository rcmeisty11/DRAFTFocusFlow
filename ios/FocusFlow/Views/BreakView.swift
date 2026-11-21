import SwiftUI

struct BreakView: View {
    @Environment(SessionEngine.self) private var engine
    @State private var breathe = false

    private let prompts = ["Stand up and stretch your shoulders.", "Look at something 20 feet away.", "Refill your water.", "Take three slow breaths."]

    var body: some View {
        VStack(spacing: 0) {
            Eyebrow(text: "Guided break", color: .ffTeal).padding(.top, 30)
            Text(mmss(engine.breakRemainingSeconds)).font(.system(size: 48, weight: .light)).monospacedDigit().padding(.top, 4)

            Circle()
                .fill(RadialGradient(colors: [Color.ffTeal.opacity(0.45), .ffTeal], center: .center, startRadius: 5, endRadius: 90))
                .frame(width: 170, height: 170)
                .scaleEffect(breathe ? 1 : 0.72)
                .overlay(Text("breathe").font(.subheadline.bold()).foregroundStyle(.white))
                .padding(.vertical, 30)
                .onAppear { withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { breathe = true } }

            Text(prompt).font(.title3.bold()).multilineTextAlignment(.center).frame(minHeight: 56).padding(.horizontal, 16)
                .animation(.easeInOut, value: prompt)
            Text("Leave the phone here. FocusFlow will bring you back and show you where you left off.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.top, 10)
            Spacer()
            Button("I'm back early") { engine.endBreak(early: true) }.buttonStyle(GhostButtonStyle()).padding(.horizontal, 24).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color.ffTeal.opacity(0.14), Color.ffBackground], startPoint: .top, endPoint: .center))
    }

    private var prompt: String {
        let elapsed = 300 - engine.breakRemainingSeconds
        return prompts[(elapsed / 75) % prompts.count]
    }
}
