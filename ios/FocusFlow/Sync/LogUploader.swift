import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

/// Uploads finished-session JSONL files to Firestore:
///   sessions/{session_id}                  — summary fields + uid
///   sessions/{session_id}/events/{event_id} — one document per event
/// Writes are idempotent (document IDs are session_id / event_id), so retries never duplicate.
/// Phones sign in anonymously and can write but never read (see firestore.rules).
final class LogUploader {
    enum Status: Equatable { case notConfigured, idle, uploading, failed(String) }

    /// Firebase is turned on only when GoogleService-Info.plist is in the app bundle.
    static let isConfigured: Bool = {
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else { return false }
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        return true
    }()

    private let logger: EventLogger
    init(logger: EventLogger) { self.logger = logger }

    /// Uploads every pending session file. Returns how many were uploaded.
    func uploadPending() async throws -> Int {
        guard Self.isConfigured else { return 0 }
        let uid = try await signIn()
        var count = 0
        for file in logger.pendingFiles() {
            let events = logger.events(in: file)
            guard let first = events.first else { logger.markUploaded(file); continue }
            // Only upload sessions that have ended; the active session's file is still growing.
            guard events.contains(where: { $0.event_type == EventType.sessionEnded.rawValue }) else { continue }
            try await upload(sessionID: first.session_id, events: events, uid: uid)
            logger.markUploaded(file)
            count += 1
        }
        return count
    }

    private func signIn() async throws -> String {
        if let u = Auth.auth().currentUser { return u.uid }
        return try await Auth.auth().signInAnonymously().user.uid
    }

    private func upload(sessionID: String, events: [LogEvent], uid: String) async throws {
        let db = Firestore.firestore()
        let sref = db.collection("sessions").document(sessionID)
        let first = events[0]
        let meta: [String: Any] = [
            "uid": uid, "session_id": sessionID, "participant_id": first.participant_id,
            "condition": first.condition, "schema_version": first.schema_version,
            "started_utc": first.timestamp_utc, "ended_utc": events.last!.timestamp_utc,
            "event_count": events.count, "uploaded_at": FieldValue.serverTimestamp(),
        ]
        // Firestore batches allow 500 writes; leave room for the session document.
        let chunks = stride(from: 0, to: events.count, by: 450).map { Array(events[$0..<min($0 + 450, events.count)]) }
        for (i, chunk) in chunks.enumerated() {
            let batch = db.batch()
            if i == 0 { batch.setData(meta, forDocument: sref) }
            for e in chunk {
                batch.setData(e.firestoreData(uid: uid), forDocument: sref.collection("events").document(e.event_id))
            }
            try await batch.commit()
        }
    }
}
