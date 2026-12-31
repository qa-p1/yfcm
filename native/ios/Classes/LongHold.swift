import AVFoundation
import CoreMotion

/// Which way the numbers of the system turn, once it is known.
private final class Way { var back: Bool? }

/// Keeps the camera as it is for long light: the same light, colour and focus for all frames, and each of them as long as it
/// may be. How the phone stands goes into the engine meanwhile, which lays the frames on each other with it.
/// Used on the queue of the session only.
final class LongHold {
  private let motion = CMMotionManager()
  private let lane = OperationQueue()
  private var before: (least: CMTime, most: CMTime)?

  /// Whether it holds now.
  var on: Bool { before != nil }

  init() {
    lane.maxConcurrentOperationCount = 1
    lane.qualityOfService = .userInteractive
  }

  /// Holds what is, with up to `wish` seconds for each frame.
  func start(_ d: AVCaptureDevice, _ wish: Double, live: UInt32) {
    guard (try? d.lockForConfiguration()) != nil else { return }
    if before == nil { before = (d.activeVideoMinFrameDuration, d.activeVideoMaxFrameDuration) }
    // The joined camera stays with the lens that it has. Another one in the middle would be another picture.
    if d.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported {
      d.setPrimaryConstituentDeviceSwitchingBehavior(.locked, restrictedSwitchingBehaviorConditions: [])
    }
    if d.isFocusModeSupported(.locked) { d.focusMode = .locked }
    if d.isWhiteBalanceModeSupported(.locked) { d.whiteBalanceMode = .locked }
    let f = d.activeFormat
    let slowest = f.videoSupportedFrameRateRanges.map { $0.maxFrameDuration.seconds }.max() ?? 1
    let shortest = f.minExposureDuration.seconds
    let light = Double(d.iso) * d.exposureDuration.seconds
    // The same light with more time and less gain. In the sun the time stays short: no gain goes below the lowest.
    let time = max(shortest, min(wish, light / Double(f.minISO), f.maxExposureDuration.seconds, slowest))
    let wait = CMTime(seconds: max(time, 1 / 30), preferredTimescale: 1_000_000)
    if wait.seconds <= slowest, d.activeVideoMaxFrameDuration.seconds < wait.seconds { d.activeVideoMaxFrameDuration = wait }
    if d.isExposureModeSupported(.custom), light > 0 {
      let gain = max(f.minISO, min(Float(light / time), f.maxISO))
      d.setExposureModeCustom(duration: CMTime(seconds: time, preferredTimescale: 1_000_000_000), iso: gain, completionHandler: nil)
    } else if d.isExposureModeSupported(.locked) {
      // Its own light, held. Frames stay short, and more of them are added.
      d.exposureMode = .locked
    }
    d.unlockForConfiguration()
    follow(live)
  }

  /// Gives the camera back to itself. Focus and light at a place are set again by the session afterwards.
  func stop(_ d: AVCaptureDevice?) {
    motion.stopDeviceMotionUpdates()
    guard let was = before else { return }
    before = nil
    guard let d, (try? d.lockForConfiguration()) != nil else { return }
    if d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
    d.activeVideoMinFrameDuration = was.least
    d.activeVideoMaxFrameDuration = was.most
    if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { d.whiteBalanceMode = .continuousAutoWhiteBalance }
    if d.isFocusModeSupported(.continuousAutoFocus) { d.focusMode = .continuousAutoFocus }
    if d.activePrimaryConstituentDeviceSwitchingBehavior != .unsupported {
      d.setPrimaryConstituentDeviceSwitchingBehavior(.auto, restrictedSwitchingBehaviorConditions: [])
    }
    d.unlockForConfiguration()
  }

  /// The attitude of the phone, a hundred times a second.
  private func follow(_ live: UInt32) {
    guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
    motion.deviceMotionUpdateInterval = 1 / 100
    // The papers do not say clearly whether the numbers bring the phone to the world or the world to the phone. Gravity
    // tells it: brought to the world it points straight down.
    let way = Way()
    motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: lane) { m, _ in
      guard let m else { return }
      let q = m.attitude.quaternion
      let g = m.gravity
      if way.back == nil {
        let asIs = Self.up(q.x, q.y, q.z, q.w, g)
        let back = Self.up(-q.x, -q.y, -q.z, q.w, g)
        // Lying flat both are the same. Then it waits, and the picture alone is followed.
        guard abs(asIs - back) > 0.2 else { return }
        way.back = back < asIs
      }
      let k: Double = way.back == true ? -1 : 1
      yfcm_live_motion(live, Float(k * q.x), Float(k * q.y), Float(k * q.z), Float(q.w))
    }
  }

  /// How far up gravity points when it is turned by this: -1 is straight down.
  private static func up(_ x: Double, _ y: Double, _ z: Double, _ w: Double, _ g: CMAcceleration) -> Double {
    2 * (x * z - y * w) * g.x + 2 * (y * z + x * w) * g.y + (1 - 2 * (x * x + y * y)) * g.z
  }
}
