import CoreMotion
import Foundation

/// Reads head direction from AirPods and similar headphones.
/// "Ahead" slowly follows you, so rolling over in bed re-centres the scene.
final class HeadTracker {
    private let manager = CMHeadphoneMotionManager()
    private var ahead: Double?
    private(set) var yaw: Double = 0

    var isAvailable: Bool { manager.isDeviceMotionAvailable }

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        ahead = nil
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let motion else { return }
            // Core Motion counts anticlockwise; the audio room counts clockwise.
            let raw = -motion.attitude.yaw * 180 / .pi
            let centre = self.ahead ?? raw
            let offset = Self.wrap(raw - centre)
            self.ahead = centre + offset * 0.0015
            self.yaw = offset
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
        ahead = nil
        yaw = 0
    }

    static func wrap(_ degrees: Double) -> Double {
        let d = (degrees + 180).truncatingRemainder(dividingBy: 360)
        return (d < 0 ? d + 360 : d) - 180
    }
}
