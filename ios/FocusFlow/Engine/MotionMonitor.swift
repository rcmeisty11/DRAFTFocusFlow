import CoreMotion
import Foundation

/// Detects the phone being picked up while FocusFlow is open.
/// Uses device-motion user acceleration only (no motion-activity permission needed).
/// Unavailable on the Simulator, where it silently does nothing.
final class MotionMonitor {
    private let manager = CMMotionManager()
    private var lastPickup = Date.distantPast
    private var quietSince = Date()
    var onPickup: (() -> Void)?

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 0.1
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let a = motion?.userAcceleration else { return }
            let g = sqrt(a.x * a.x + a.y * a.y + a.z * a.z)
            let now = Date()
            if g < 0.05 { self.quietSince = now; return }
            // A pickup is a jolt after at least 3 s of stillness, at most once every 10 s.
            if g > 0.35, now.timeIntervalSince(self.quietSince) < 1.0,
               now.timeIntervalSince(self.lastPickup) > 10 {
                self.lastPickup = now
                self.onPickup?()
            }
        }
    }

    func stop() { if manager.isDeviceMotionActive { manager.stopDeviceMotionUpdates() } }
}

/// Looks back at what the phone's motion coprocessor recorded while FocusFlow was suspended:
/// steps and walking/running/driving time. Needs the Motion & Fitness permission.
final class MotionHistory {
    struct Summary {
        var available: Bool
        var steps: Int?
        var movingSeconds: TimeInterval
    }

    private let activity = CMMotionActivityManager()
    private let pedometer = CMPedometer()

    static var isAuthorized: Bool { CMMotionActivityManager.authorizationStatus() == .authorized }

    /// Shows the Motion & Fitness prompt the first time (iOS asks on the first query).
    func requestPermission() {
        guard CMMotionActivityManager.isActivityAvailable(),
              CMMotionActivityManager.authorizationStatus() == .notDetermined else { return }
        let now = Date()
        activity.queryActivityStarting(from: now.addingTimeInterval(-60), to: now, to: .main) { _, _ in }
    }

    func summary(from: Date, to: Date) async -> Summary {
        guard Self.isAuthorized, to > from else { return Summary(available: false, steps: nil, movingSeconds: 0) }
        let steps = await stepCount(from: from, to: to)
        let moving = await movingSeconds(from: from, to: to)
        return Summary(available: true, steps: steps, movingSeconds: moving)
    }

    private func stepCount(from: Date, to: Date) async -> Int? {
        guard CMPedometer.isStepCountingAvailable() else { return nil }
        return await withCheckedContinuation { c in
            pedometer.queryPedometerData(from: from, to: to) { data, _ in c.resume(returning: data?.numberOfSteps.intValue) }
        }
    }

    /// Seconds in [from, to] classified as walking, running, cycling or in a vehicle.
    private func movingSeconds(from: Date, to: Date) async -> TimeInterval {
        guard CMMotionActivityManager.isActivityAvailable() else { return 0 }
        // Start a bit earlier so we also get the activity already in progress at `from`.
        let acts: [CMMotionActivity] = await withCheckedContinuation { c in
            activity.queryActivityStarting(from: from.addingTimeInterval(-600), to: to, to: .main) { a, _ in c.resume(returning: a ?? []) }
        }
        var total = 0.0
        for (i, a) in acts.enumerated() where (a.walking || a.running || a.cycling || a.automotive) && a.confidence != .low {
            let end = i + 1 < acts.count ? acts[i + 1].startDate : to
            let overlap = min(end, to).timeIntervalSince(max(a.startDate, from))
            if overlap > 0 { total += overlap }
        }
        return total
    }
}
