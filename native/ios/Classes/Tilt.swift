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

/// Each time the phone is shaken: how strong, 0 to 1. It runs only while an instant photo comes. Shaking means that the
/// push turns around twice within half a second, so a step or a bump is not one.
final class Shake: NSObject, FlutterStreamHandler {
  private let motion = CMMotionManager()
  private var last = CMAcceleration(x: 0, y: 0, z: 0)
  private var turns: [TimeInterval] = []

  func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    guard motion.isDeviceMotionAvailable else { return nil }
    turns = []
    last = CMAcceleration(x: 0, y: 0, z: 0)
    motion.deviceMotionUpdateInterval = 1 / 50
    motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
      // Without gravity, in g.
      guard let self, let m else { return }
      let a = m.userAcceleration
      let much = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
      guard much > 1.1 else { return }
      let along = a.x * self.last.x + a.y * self.last.y + a.z * self.last.z
      self.last = a
      guard along < 0 else { return }
      self.turns = self.turns.filter { m.timestamp - $0 < 0.5 } + [m.timestamp]
      guard self.turns.count >= 2 else { return }
      self.turns = []
      events(min(1, (much - 1.1) / 2))
    }
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    motion.stopDeviceMotionUpdates()
    return nil
  }
}
