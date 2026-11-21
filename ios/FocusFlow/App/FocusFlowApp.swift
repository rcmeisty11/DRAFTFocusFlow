import SwiftUI
import UserNotifications

@main
struct FocusFlowApp: App {
    @State private var engine: SessionEngine

    init() {
        UNUserNotificationCenter.current().delegate = Notifications.shared
        _ = LogUploader.isConfigured   // configures Firebase if GoogleService-Info.plist is bundled
        _engine = State(initialValue: SessionEngine(prefs: Preferences()))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(engine)
                .tint(.ffIndigo)
        }
    }
}

struct RootView: View {
    @Environment(SessionEngine.self) private var engine
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Color.ffBackground.ignoresSafeArea()
            if !engine.prefs.consented || engine.prefs.participantID == nil {
                OnboardingView()
            } else {
                switch engine.screen {
                case .home: HomeTabs()
                case .active: ActiveSessionView()
                case .onBreak: BreakView()
                case .summary: SummaryView()
                }
            }
            if let o = engine.overlay { OverlayHost(overlay: o).zIndex(10) }
        }
        .animation(.easeOut(duration: 0.2), value: engine.overlay?.id)
        .onChange(of: phase) { _, p in engine.scenePhaseChanged(p) }
        #if DEBUG
        .task { await runDemoLaunchArgument() }
        #endif
    }

    #if DEBUG
    /// Debug launch argument for screenshots/demos: -demo drift | long | checkin | break | summary
    @MainActor private func runDemoLaunchArgument() async {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count, engine.prefs.participantID != nil else { return }
        let step = { (s: Double) in try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        engine.startSession(task: engine.prefs.lastTask.isEmpty ? "Ubicomp readings" : engine.prefs.lastTask,
                            goal: engine.prefs.lastGoal.isEmpty ? "Finish Dey (2001) and note the definition of context" : engine.prefs.lastGoal)
        await step(0.5)
        switch args[i + 1] {
        case "drift": engine.demoQuickExits()
        case "long": engine.demoLongStretch()
        case "checkin": engine.demoSkipAhead(); engine.demoCheckinNow()
        case "break":
            engine.demoLongStretch(); await step(0.3)
            if case .intervention(let iv) = engine.overlay { engine.respond(iv, .accept) }
        case "summary":
            engine.demoSkipAhead(); engine.demoCheckinNow(); await step(0.3)
            if case .checkin(let c) = engine.overlay { engine.answerCheckin(c, rating: 4, pulling: "Nothing") }
            engine.demoQuickExits(); await step(0.3)
            if case .intervention(let iv) = engine.overlay { engine.respond(iv, .accept, nextStep: "Read section 3") }
            engine.closeOverlay(); await step(0.3)
            engine.demoSkipAhead(); engine.demoSkipAhead(); engine.endSession()
        default: break
        }
    }
    #endif
}

struct HomeTabs: View {
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            StartView(openPreferences: { tab = 2 })
                .tabItem { Label("Session", systemImage: "timer") }.tag(0)
            DashboardView()
                .tabItem { Label("Dashboard", systemImage: "chart.bar") }.tag(1)
            PreferencesView()
                .tabItem { Label("Preferences", systemImage: "slider.horizontal.3") }.tag(2)
        }
        .onReceive(NotificationCenter.default.publisher(for: .ffShowDashboard)) { _ in tab = 1 }
    }
}

extension Notification.Name { static let ffShowDashboard = Notification.Name("ffShowDashboard") }
