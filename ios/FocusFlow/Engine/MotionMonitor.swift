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
