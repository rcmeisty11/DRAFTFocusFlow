"""Pull FocusFlow session logs from Firestore and build a check-in training table.

Usage:
    pip install firebase-admin pandas scikit-learn
    python ml/pull_logs.py --key secrets/service-account.json --out data

Writes:
    data/raw/<session_id>.jsonl   one file per session, same format the app exports
    data/checkins.csv             one row per ANSWERED check-in: the feature snapshot taken
                                  before the prompt (no leakage) + the rating as the label

Keep the service-account key and data/ out of git.
"""
import argparse
import json
import pathlib

import pandas as pd

FEATURES = [
    "session_elapsed_minutes",
    "background_events_last_5m",
    "background_seconds_last_5m",
    "minutes_since_last_break",
    "pickups_last_5m",
    "has_previous_response",
    "previous_support_response",
]


def pull(key: str, raw_dir: pathlib.Path) -> None:
    import firebase_admin
    from firebase_admin import credentials, firestore

    firebase_admin.initialize_app(credentials.Certificate(key))
    db = firestore.client()
    raw_dir.mkdir(parents=True, exist_ok=True)
    n = 0
    for s in db.collection("sessions").stream():
        events = [e.to_dict() for e in s.reference.collection("events").stream()]
        events.sort(key=lambda e: e["timestamp_utc"])
        with open(raw_dir / f"{s.id}.jsonl", "w") as f:
            for e in events:
                e.pop("uid", None)  # Firebase auth id is not needed for analysis
                f.write(json.dumps(e) + "\n")
        n += 1
    print(f"pulled {n} sessions -> {raw_dir}")


def build_checkins(raw_dir: pathlib.Path) -> pd.DataFrame:
    rows = []
    for path in sorted(raw_dir.glob("*.jsonl")):
        events = [json.loads(l) for l in path.read_text().splitlines() if l.strip()]
        shown = {e["payload"]["checkin_id"]: e for e in events if e["event_type"] == "checkin_shown"}
        for e in events:
            if e["event_type"] != "checkin_answered" or e["payload"].get("rating") is None:
                continue  # skipped check-ins give no label; never infer "no" from silence
            s = shown.get(e["payload"]["checkin_id"])
            if not s:
                continue
            snap = s["payload"]["feature_snapshot"]
            rows.append({
                "participant_id": e["participant_id"],
                "session_id": e["session_id"],
                "condition": e["condition"],
                "checkin_id": e["payload"]["checkin_id"],
                **{k: snap.get(k) for k in FEATURES},
                "rating": e["payload"]["rating"],
                "support_needed": int(e["payload"]["rating"] <= 2),  # label threshold: confirm after pilot
            })
    return pd.DataFrame(rows)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--key", help="service-account JSON (omit to rebuild from existing raw files)")
    ap.add_argument("--out", default="data")
    a = ap.parse_args()
    out = pathlib.Path(a.out)
    if a.key:
        pull(a.key, out / "raw")
    df = build_checkins(out / "raw")
    df.to_csv(out / "checkins.csv", index=False)
    print(f"{len(df)} labeled check-ins from {df['participant_id'].nunique() if len(df) else 0} participants -> {out/'checkins.csv'}")
    if len(df):
        print("TEAM-* rows are pilot/development data; report final results on FF-* participants only.")
