# FocusFlow: DRAFT proof of concept

| Folder | What it is |
|---|---|
| `index.html` | Clickable browser prototype (below) |
| `ios/` | **Working SwiftUI iPhone app.** See `ios/README.md` to run it and turn on Firebase |
| `firebase/firestore.rules` | Write-only security rules for the log upload |
| `ml/pull_logs.py` | Pulls logs from Firestore → `data/checkins.csv` training table |

Open `index.html` in any browser. It runs offline and needs no install.

This clickable prototype shows the full FocusFlow loop from the proposal:
session setup → sensing → support-need estimate → intervention policy → intervention → resume → reflection → dashboard.
It is a mockup for demos. It is not the SwiftUI app.

## 2-minute demo script
1. **Start screen**: Point out the task and goal fields, the planned length, and Companion vs. Timer-only (the two study conditions). Press **Start session**.
2. **Drifting: 3 quick exits** (right panel): The estimate jumps past the threshold, and a **refocus nudge** appears. It restates the goal, explains why it appeared, and asks for a next step. Type a step and tap **Back to it**. The resume card shows that step.
3. Point at the **Policy** row: it's now holding because of the 20-minute cooldown, so the model can't nag.
4. **Long stretch: 50 min, no break**: A **break suggestion** appears. Accept it to see the **guided break**, then the **resume card**.
5. **Leave app**, then trigger a scenario: the suggestion arrives as a **lock-screen notification** instead. Tap it to return.
6. **Model unavailable**: The decision switches to the **rules baseline/fallback**.
7. **Check-in now**: The 1–5 check-in that becomes a training label. Its feature snapshot is logged *before* the answer, so no leakage.
8. **End session** → reflection summary (drift timeline, "was it helpful?") → **View dashboard** → **Preferences** (sensitivity, cooldown, quiet period, export or delete data).

## What's real vs. simulated
- The features and event names follow `focusflow/docs/data-schema.md`. **Export my data** (in Preferences) downloads real JSONL.
- The phone's signals are simulated with the panel buttons. iOS can only see that FocusFlow was left, not which app was opened.
- The model weights are **hand-set for the demo, not trained**. The dashboard's weekly numbers are example data.
- Sim speed defaults to 30× (a 45-minute session takes about 90 seconds).
