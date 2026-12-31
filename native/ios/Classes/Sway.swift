import CoreMotion
import Flutter

/// How fast the phone turns, in degrees a second, for the steady shot. It runs only while the shutter waits.
final class Sway: NSObject, FlutterStreamHandler {
  private let motion = CMMotionManager()

  func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    guard motion.isGyroAvailable else { return nil }
    motion.gyroUpdateInterval = 1 / 100
    motion.startGyroUpdates(to: .main) { g, _ in
      guard let r = g?.rotationRate else { return }
      events((r.x * r.x + r.y * r.y + r.z * r.z).squareRoot() * 180 / .pi)
    }
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    motion.stopGyroUpdates()
    return nil
  }
}
