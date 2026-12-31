import AVFoundation
import Foundation

/// Light, focus and white that a person holds by hand, on the queue of the session. A value that is missing stays with the
/// phone. An iPhone has no way to hold only the ISO or only the shutter, so the other one is followed here.
final class ProControls {
  /// What Dart asked for, see `ProAsk` in `lib/core/capture/pro.dart`.
  struct Ask: Equatable {
    var iso: Double?
    var shutter: Double?
    var focus: Double?
    var kelvin: Double?
    var tint = 0.0
    var meter = "whole"
    var kind = "auto"
    var format = "usual"
    var size = 0
    var closeUp = "auto"

    init(_ m: [String: Any] = [:]) {
      iso = m["iso"] as? Double
      shutter = m["shutter"] as? Double
      focus = m["focus"] as? Double
      kelvin = m["kelvin"] as? Double
      tint = m["tint"] as? Double ?? 0
      meter = m["meter"] as? String ?? "whole"
      kind = m["kind"] as? String ?? "auto"
      format = m["format"] as? String ?? "usual"
      size = m["size"] as? Int ?? 0
      closeUp = m["closeUp"] as? String ?? "auto"
    }

    var light: Bool { iso != nil || shutter != nil }
    /// The camera that joins several lenses cannot be held by hand, so one lens takes over.
    var holds: Bool { light || focus != nil || kelvin != nil }
    var raw: Bool { kind == "natural" || format == "raw" || format == "both" || format == "heif10" }
    /// RAW that the phone has already joined from several moments. Natural never wants that.
    var joinedRaw: Bool { raw && kind != "natural" }
  }

  private(set) var ask = Ask()
  /// What the device was last told, and which one it was.
  private var told = Ask()
  private var toldTo = ""
  /// How quickly pictures came before a time was held by hand.
  private var pace: (least: CMTime, most: CMTime)?
  /// Where only the light is measured, as the device counts.
  private var spot = CGPoint(x: 0.5, y: 0.5)

  // MARK: what a lens can do

  private static func fits<T: Comparable>(_ v: T, _ low: T, _ high: T) -> T { max(low, min(v, high)) }

  /// Sizes of photos in megapixels. The one with 24 comes only minutes later through the photos of the system, so it is
  /// left out.
  static func sizes(_ f: AVCaptureDevice.Format) -> [Int: CMVideoDimensions] {
    var out: [Int: CMVideoDimensions] = [:]
    for d in f.supportedMaxPhotoDimensions where !(d.width == 5712 && d.height == 4284) {
      let much = Int(d.width) * Int(d.height) / 1_000_000
      if much >= 5 { out[much] = d }
    }
    return out
  }

  /// The words of `ProCan`.
  static func can(_ d: AVCaptureDevice, _ f: AVCaptureDevice.Format, closeUp: Bool) -> [String: Any] {
    let back = d.position == .back
    let many = Self.sizes(f).keys.sorted()
    var kinds = ["auto"]
    if back { kinds.append("natural") }
    kinds.append("night")
    if many.count > 1 { kinds.append("max") }
    let formats: [String] = back ? ["usual", "jpeg", "heif10", "both", "raw"] : ["usual", "jpeg"]
    let meters: [String] = measuresAreas(d) ? ["whole", "centre", "spot", "highlights"] : ["whole", "highlights"]
    var out: [String: Any] = [
      "focus": d.isLockingFocusWithCustomLensPositionSupported,
      "closeUp": closeUp,
      "sizes": many.count > 1 ? many : [Int](),
      "formats": formats,
      "kinds": kinds,
      "meters": meters,
    ]
    if d.isExposureModeSupported(.custom) {
      out["iso"] = [Double(f.minISO), Double(f.maxISO)]
      out["shutter"] = [f.minExposureDuration.seconds, f.maxExposureDuration.seconds]
    }
    if d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
      out["kelvin"] = [2000.0, 10000.0]
      out["tint"] = true
      out["grey"] = true
    }
    return out
  }

  /// Before iOS 26 a phone measures at a point and not in an area, and that is what a tap does.
  private static func measuresAreas(_ d: AVCaptureDevice) -> Bool {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) { return d.isExposureRectOfInterestSupported }
    #endif
    return false
  }

  // MARK: setting

  /// Takes what Dart says. Only when it says something about this.
  func take(_ args: [String: Any]) {
    if let m = args["pro"] as? [String: Any] { ask = Ask(m) }
  }

  /// The light is measured at this place from now on.
  func measure(_ at: CGPoint?, _ d: AVCaptureDevice) {
    spot = at ?? CGPoint(x: 0.5, y: 0.5)
    guard ask.meter == "spot", (try? d.lockForConfiguration()) != nil else { return }
    area(d)
    d.unlockForConfiguration()
  }

  /// Tells the device what has changed. `all` after it was opened anew, because then it has forgotten everything.
  func apply(_ d: AVCaptureDevice, all: Bool = false) {
    let first = all || toldTo != d.uniqueID
    let was = first ? Ask() : told
    // Another camera was opened, with a pace of its own.
    if toldTo != d.uniqueID { pace = nil }
    guard first || was != ask, (try? d.lockForConfiguration()) != nil else { return }
    defer { d.unlockForConfiguration() }
    told = ask
    toldTo = d.uniqueID
    if was.meter != ask.meter { area(d) }
    if first || was.iso != ask.iso || was.shutter != ask.shutter { light(d) }
    if first || was.focus != ask.focus { focus(d) }
    if first || was.kelvin != ask.kelvin || was.tint != ask.tint { white(d) }
    if d.isVirtualDevice, d.primaryConstituentDeviceSwitchingBehavior != .unsupported {
      let free = ask.closeUp != "off"
      d.setPrimaryConstituentDeviceSwitchingBehavior(free ? .auto : .restricted, restrictedSwitchingBehaviorConditions: [])
    }
  }

  private func light(_ d: AVCaptureDevice) {
    guard ask.light, d.isExposureModeSupported(.custom) else {
      if d.exposureMode == .custom, d.isExposureModeSupported(.continuousAutoExposure) { d.exposureMode = .continuousAutoExposure }
      // A long time has made the picture slow, and that stays until somebody says otherwise.
      if let pace {
        d.activeVideoMinFrameDuration = pace.least
        d.activeVideoMaxFrameDuration = pace.most
      }
      pace = nil
      return
    }
    if pace == nil { pace = (d.activeVideoMinFrameDuration, d.activeVideoMaxFrameDuration) }
    let time = ask.shutter.map { CMTime(seconds: $0, preferredTimescale: 1_000_000_000) } ?? d.exposureDuration
    expose(d, time, ask.iso.map { Float($0) } ?? d.iso)
  }

  private func expose(_ d: AVCaptureDevice, _ time: CMTime, _ iso: Float) {
    let f = d.activeFormat
    let time = CMTimeMaximum(f.minExposureDuration, CMTimeMinimum(f.maxExposureDuration, time))
    d.setExposureModeCustom(duration: time, iso: Self.fits(iso, f.minISO, f.maxISO), completionHandler: nil)
  }

  private func focus(_ d: AVCaptureDevice) {
    if let near = ask.focus, d.isLockingFocusWithCustomLensPositionSupported {
      // For the device 0 is near and 1 is far.
      d.setFocusModeLocked(lensPosition: Float(1 - Self.fits(near, 0, 1)), completionHandler: nil)
    } else if d.focusMode == .locked, d.isFocusModeSupported(.continuousAutoFocus) {
      d.focusMode = .continuousAutoFocus
    }
  }

  private func white(_ d: AVCaptureDevice) {
    if let kelvin = ask.kelvin, d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
      let want = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
        temperature: Float(Self.fits(kelvin, 2000, 10000)), tint: Float(Self.fits(ask.tint, -100, 100) * 1.5))
      d.setWhiteBalanceModeLocked(with: Self.inside(d.deviceWhiteBalanceGains(for: want), d), completionHandler: nil)
    } else if d.whiteBalanceMode == .locked, d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
      d.whiteBalanceMode = .continuousAutoWhiteBalance
    }
  }

  /// Gains outside of what the device knows end the app, so they are cut before they are used.
  private static func inside(_ g: AVCaptureDevice.WhiteBalanceGains, _ d: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains {
    let top = d.maxWhiteBalanceGain
    return AVCaptureDevice.WhiteBalanceGains(
      redGain: fits(g.redGain, 1, top), greenGain: fits(g.greenGain, 1, top), blueGain: fits(g.blueGain, 1, top))
  }

  private func area(_ d: AVCaptureDevice) {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *), d.isExposureRectOfInterestSupported { measured(d) }
    #endif
  }

  #if compiler(>=6.2)
  @available(iOS 26.0, *)
  private func measured(_ d: AVCaptureDevice) {
    let least = d.minExposureRectOfInterestSize
    let box: CGRect
    switch ask.meter {
    case "centre": box = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
    case "spot":
      let (w, h) = (max(0.06, least.width), max(0.08, least.height))
      box = CGRect(x: Self.fits(spot.x - w / 2, 0, 1 - w), y: Self.fits(spot.y - h / 2, 0, 1 - h), width: w, height: h)
    default:
      // A place that was tapped goes on to count.
      if spot != CGPoint(x: 0.5, y: 0.5) { return }
      box = CGRect(x: 0, y: 0, width: 1, height: 1)
    }
    d.exposureRectOfInterest = box
    if !ask.light, d.exposureMode != .locked, d.isExposureModeSupported(.continuousAutoExposure) {
      d.exposureMode = .continuousAutoExposure
    }
  }
  #endif

  // MARK: following

  /// With one of the two held, the other one goes after the light. Called about fifteen times a second.
  func follow(_ d: AVCaptureDevice) {
    guard (ask.iso == nil) != (ask.shutter == nil), d.exposureMode == .custom else { return }
    let off = Double(d.exposureTargetOffset)
    // Small steps would never end, and half of the way keeps it from swinging.
    guard off.isFinite, abs(off) > 0.08, (try? d.lockForConfiguration()) != nil else { return }
    defer { d.unlockForConfiguration() }
    let by = pow(2, -Self.fits(off, -3, 3) * 0.5)
    if ask.iso == nil {
      expose(d, d.exposureDuration, d.iso * Float(by))
    } else {
      expose(d, CMTimeMultiplyByFloat64(d.exposureDuration, multiplier: by), d.iso)
    }
  }

  /// The words of `ProNow`.
  func now(_ d: AVCaptureDevice, zoom: Double, factor: (AVCaptureDevice) -> Double) -> [String: Any] {
    let white = d.temperatureAndTintValues(for: Self.inside(d.deviceWhiteBalanceGains, d))
    let lens = d.isVirtualDevice ? d.activePrimaryConstituent ?? d : d
    var out: [String: Any] = [
      "focus": 1 - Double(d.lensPosition), "kelvin": Double(white.temperature), "tint": Double(white.tint) / 1.5,
      "closeUp": lens.deviceType == .builtInUltraWideCamera && zoom > 0.98, "lens": factor(lens),
    ]
    let off = Double(d.exposureTargetOffset)
    out["off"] = ask.light && off.isFinite ? off : 0.0
    return out
  }

  /// White as the card in the middle of the picture needs it.
  func grey(_ d: AVCaptureDevice, middle: [Double]) -> [Double]? {
    // Nothing can be measured in the dark or on a card that is burnt out.
    if let most = middle.max(), most < 0.005 || most > 0.98 { return nil }
    guard d.isLockingWhiteBalanceWithCustomDeviceGainsSupported else { return nil }
    let gains = d.grayWorldDeviceWhiteBalanceGains
    guard gains.redGain > 0, gains.greenGain > 0, gains.blueGain > 0 else { return nil }
    let t = d.temperatureAndTintValues(for: Self.inside(gains, d))
    return [Self.fits(Double(t.temperature), 2000, 10000), Self.fits(Double(t.tint) / 1.5, -100, 100)]
  }

  // MARK: photos

  /// What the session must be made ready for. When this changes, it is opened anew.
  var setUp: String { "\(ask.size) \(ask.kind == "max") \(ask.joinedRaw)" }

  /// The size that was asked for, or the usual one: twelve megapixels are merged well and quickly.
  func size(_ f: AVCaptureDevice.Format) -> CMVideoDimensions? {
    let all = Self.sizes(f)
    if ask.kind == "max", let most = all.keys.max() { return all[most] }
    if let asked = all[ask.size] { return asked }
    return all.filter { $0.key >= 12 }.min { $0.key < $1.key }?.value ?? all.max { $0.key < $1.key }?.value
  }

  /// The usual size, for photos that come in a row. Large ones would fill the memory.
  func small(_ photos: AVCapturePhotoOutput, _ d: AVCaptureDevice) -> CMVideoDimensions {
    let most = photos.maxPhotoDimensions
    guard let usual = Self.sizes(d.activeFormat).filter({ $0.key >= 12 }).min(by: { $0.key < $1.key })?.value else { return most }
    return Int(usual.width) * Int(usual.height) < Int(most.width) * Int(most.height) ? usual : most
  }

  /// The settings of one photo, and whether its RAW becomes a HEIF with 10 bits. RAW only comes when `raw` is set.
  func settings(_ photos: AVCapturePhotoOutput, _ d: AVCaptureDevice, raw: Bool) -> (AVCapturePhotoSettings, deep: Bool) {
    let format = codec(photos)
    let types = photos.availableRawPhotoPixelFormatTypes
    let joined = ask.joinedRaw ? types.first { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) } : nil
    let type = joined ?? types.first { !AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
    let deep = ask.format == "heif10"
    let s: AVCapturePhotoSettings
    if raw || deep, let type {
      s = ask.format == "both"
        ? AVCapturePhotoSettings(rawPixelFormatType: type, processedFormat: format) : AVCapturePhotoSettings(rawPixelFormatType: type)
      // One moment, and nothing done to it. Any other quality ends the app with a RAW of this kind.
      s.photoQualityPrioritization = joined == nil ? .speed : .quality
      if joined != nil { s.maxPhotoDimensions = photos.maxPhotoDimensions }
      return (s, deep)
    }
    s = AVCapturePhotoSettings(format: format)
    // Light that is held by hand would be changed when several pictures are joined.
    s.photoQualityPrioritization = ask.light ? .speed : ask.kind == "night" || ask.kind == "max" ? .quality : .balanced
    s.maxPhotoDimensions = photos.maxPhotoDimensions
    return (s, false)
  }

  func codec(_ photos: AVCapturePhotoOutput) -> [String: Any] {
    let hevc = ask.format != "jpeg" && photos.availablePhotoCodecTypes.contains(.hevc)
    return [AVVideoCodecKey: hevc ? AVVideoCodecType.hevc : AVVideoCodecType.jpeg]
  }
}
