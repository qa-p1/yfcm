import CoreMotion
import Flutter

/// Degrees between the horizon and the picture, for the level. It runs only while somebody listens.
final class Tilt: NSObject, FlutterStreamHandler {
  private let motion = CMMotionManager()

  func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    guard motion.isDeviceMotionAvailable else { return nil }
    motion.deviceMotionUpdateInterval = 1 / 30
    motion.startDeviceMotionUpdates(to: .main) { m, _ in
      guard let g = m?.gravity else { return }
      // Lying flat there is no horizon.
      if abs(g.z) > 0.94 { return }
      let angle = atan2(g.x, -g.y) * 180 / .pi
      // The nearest quarter counts, so that it works in every way to hold the phone.
      events(angle - (angle / 90).rounded() * 90)
    }
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    motion.stopDeviceMotionUpdates()
    return nil
  }
}
