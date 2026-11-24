# FocusFlow iOS: DRAFT build

A working SwiftUI iPhone app (iOS 17+) that implements the proposal's full loop:
session setup → sensing → features → support-need estimate → intervention policy → interventions → logging → reflection and dashboard → Firebase upload.

This is a **draft** kept outside the team repo (`~/Desktop/focusflow`). Copy pieces into the team project when they're ready.

## Run it
```bash
cd "~/Desktop/DRAFT FocusFlow/ios"
xcodegen generate          # after adding or removing files
open FocusFlow.xcodeproj   # pick an iPhone simulator, then press Run
```
On first launch, enter a study ID (`FF-0427` or `TEAM-01`) and agree to the consent text.

**Demo menu:** In DEBUG builds, the session screen has a **Demo** menu in the top-right corner:
- Simulate exits, a long stretch without a break, or a phone pickup
- Skip ahead 5 minutes or trigger a check-in
- Turn the model off to use the rules fallback
- Open a live **model inspector** that shows the features, score, threshold, rules, and policy

The menu is not compiled into release builds. The Simulator has no motion sensor, so pickups only come from the Demo menu there. On a real iPhone they are sensed.

**Launch arguments for screenshots:** `-demo drift|long|break|checkin|summary`

## Turn on Firebase upload
The app runs without Firebase, keeping logs on the phone with JSONL export. To turn on upload:
1. In the Firebase console (project **focusflow**), add an **iOS app** with bundle ID `edu.gatech.focusflow.draft`.
2. Download `GoogleService-Info.plist` and place it at `ios/FocusFlow/GoogleService-Info.plist`. Then run `xcodegen generate`.
3. Under **Authentication → Sign-in method**, enable **Anonymous**.
4. Create a **Firestore database**, and paste `../firebase/firestore.rules` into **Firestore → Rules**.
5. Run the app and finish a session. Preferences → Upload should show "Up to date", and a document should appear in `sessions/` in the console.

Never commit `GoogleService-Info.plist`, service-account keys, or participant data.

## How it maps to the proposal
| Proposal | Code |
|---|---|
| Logging contract (`docs/data-schema.md` v0.1) | `Model/LogEvent.swift`, `Engine/EventLogger.swift` (one JSONL file per session) |
| Features over a 5-min window | `FeatureVector` in `Engine/SupportEstimator.swift` |
| Lightweight model + rules baseline/fallback | `LogisticModel` (demo weights; drop in `support_model.json` to replace) and `RulesBaseline` |
| Intervention policy (cooldown, snooze, warm-up, quiet, preferences) | `InterventionPolicy` |
| Leaving the app (the main iOS signal) | `SessionEngine.scenePhaseChanged`: each stretch out of the app is classified on return (`ReturnKind`) from lock detection + motion history (`MotionHistory`): walking around or a short app switch counts as away; phone locked and still, or 2+ min with no lock and no movement, doesn't (and asks "on track?"). Schedules one refocus notification while away |
| Phone pickups | `Engine/MotionMonitor.swift` (device-motion only, no permission prompt) |
| Check-ins with snapshot taken before the prompt | `SessionEngine.showCheckin` |
| Guided break → resume card, refocus with next step | `Views/Overlays.swift`, `Views/BreakView.swift` |
| Reflection + dashboard | `Views/SummaryView.swift`, `Views/DashboardView.swift` (Swift Charts) |
| Firestore upload, write-only | `Sync/LogUploader.swift`, `../firebase/firestore.rules` |
| Training table for Rohit | `../ml/pull_logs.py` → `data/checkins.csv` |

## Swapping in the trained model
Export the trained logistic regression as `support_model.json`, add it to `FocusFlow/`, and run `xcodegen generate`:
```json
{"version": "lr-2026-11-23", "feature_order": ["background_events_last_5m", "..."],
 "coefficients": [0.0], "intercept": 0.0, "threshold": 0.55}
```
Supported feature names: the six schema features plus `has_previous_response` and `previous_checkin_deficit`. Before the study, check that the Swift scores match the Python scores on the same rows.

## Known limits (honest list)
- iOS suspends the app in the background, so the model can't run while the student is away. The app schedules one refocus notification for 3 minutes later (if the policy allows) and logs whether it was delivered and opened.
- The model weights are hand-set (`demo-0.1`), not trained.
- The check-in uses the 1–5 sketch question. `data-schema.md` proposes a yes/no "Would a suggestion help right now?" question. The team should pick one before the pilot.
