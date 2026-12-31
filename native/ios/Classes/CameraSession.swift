import AVFoundation
import UIKit

/// The camera of an iPhone or iPad: lenses, feed, photo. Everything about it runs on its own queue.
final class CameraSession: NSObject {
  /// Tells Dart what happens. Called on the main thread.
  var say: (([String: Any]) -> Void)?
  var texture: ((UInt32) -> LiveTexture?)?

  private let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "yfcm.session", qos: .userInitiated)
  private let frames = DispatchQueue(label: "yfcm.frames", qos: .userInteractive)
  private let paint = DispatchQueue(label: "yfcm.paint", qos: .userInteractive)
  private let photos = AVCapturePhotoOutput()
  private let feed = AVCaptureVideoDataOutput()
  private var input: AVCaptureDeviceInput?
  private var watched: [NSKeyValueObservation] = []
  private var live: UInt32 = 0
  private var status = "closed"
  private var wanted = false
  private var shots: [Int64: Shot] = [:]
  private let hand = ProControls()
  private var running: PhotoRow?
  /// What the format was chosen for, and the places and the light that were asked for last.
  private var prepared = ""
  private var places: [String: Any] = [:]
  /// The sliders of the camera button, from iOS 18 on, and the cameras in its list.
  private var button: Any?
  private var offered: (names: [String], now: Int) = ([], 0)
  private var ev = 0.0
  private let long = LongHold()

  // What Dart asked for.
  private var side = "back"
  private var fixed = false
  private var zoom = 1.0
  private var flash = "off"
  /// How far away things are comes with each photo, for a portrait.
  private var wantsDepth = false

  // Written on `frames`, read on `paint`.
  private let slot = NSLock()
  private var next: (buffer: CVPixelBuffer, log: Bool)?
  private var painting = false
  private weak var screen: LiveTexture?

  override init() {
    super.init()
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(interrupted), name: .AVCaptureSessionWasInterrupted, object: session)
    center.addObserver(self, selector: #selector(resumed), name: .AVCaptureSessionInterruptionEnded, object: session)
    center.addObserver(self, selector: #selector(moved), name: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil)
    center.addObserver(self, selector: #selector(failed), name: .AVCaptureSessionRuntimeError, object: session)
  }

  // MARK: lenses

  private static let physical: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera]

  private static func devices(_ side: AVCaptureDevice.Position) -> [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(deviceTypes: physical, mediaType: .video, position: side).devices
  }

  /// The camera that changes its lens by itself, and the factor of its widest one.
  private static func joined() -> AVCaptureDevice? {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera], mediaType: .video, position: .back
    ).devices.first
  }

  /// How far a lens sees, compared with the usual one: 0.5, 1, 5.
  private static func factor(_ device: AVCaptureDevice) -> Double {
    guard device.position == .back, device.deviceType != .builtInWideAngleCamera,
      let usual = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    else { return 1 }
    if device.isVirtualDevice {
      return device.constituentDevices.map(factor).min() ?? 1
    }
    let wide = { (d: AVCaptureDevice) in tan(Double(d.activeFormat.videoFieldOfView) * .pi / 360) }
    let f = wide(usual) / max(wide(device), 0.01)
    // The numbers that the system camera shows.
    return [0.5, 2, 2.5, 3, 4, 5, 8].min { abs($0 - f) < abs($1 - f) } ?? f
  }

  func lenses() -> [[String: Any]] {
    (Self.devices(.back) + Self.devices(.front)).map { d in
      let f = Self.factor(d)
      return [
        "id": d.uniqueID, "side": d.position == .front ? "front" : "back", "factor": f,
        "focal35": Self.focal(d), "flash": d.hasFlash, "focus": d.isFocusPointOfInterestSupported,
        "raw": d.position == .back, "maxZoom": d.position == .front ? 3.0 : 15.0, "name": d.localizedName,
        "pro": ProControls.can(d, Self.best(d) ?? d.activeFormat, closeUp: d.position == .back && Self.near() != nil),
      ]
    }
  }

  /// The lens for things that are very close: the wide one, where it can focus, on a phone that has more than one.
  private static func near() -> AVCaptureDevice? {
    guard joined() != nil else { return nil }
    return AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back).flatMap {
      $0.isFocusModeSupported(.continuousAutoFocus) ? $0 : nil
    }
  }

  private static func focal(_ d: AVCaptureDevice) -> Int {
    // The width of 35 mm film is 36 mm.
    Int((18 / tan(Double(d.activeFormat.videoFieldOfView) * .pi / 360)).rounded())
  }

  // MARK: opening

  func open(_ args: [String: Any], done: @escaping (String?) -> Void) {
    queue.async { [self] in
      live = UInt32(args["live"] as? Int ?? 0)
      take(args)
      wanted = true
      DispatchQueue.main.sync { screen = texture?(live) }
      switch AVCaptureDevice.authorizationStatus(for: .video) {
      case .authorized: start(done)
      case .notDetermined:
        tell("opening")
        AVCaptureDevice.requestAccess(for: .video) { ok in
          self.queue.async { if ok { self.start(done) } else { self.tell("refused"); done(nil) } }
        }
      case .restricted: tell("limited"); done(nil)
      default: tell("refused"); done(nil)
      }
    }
  }

  private func take(_ args: [String: Any]) {
    side = args["side"] as? String ?? side
    fixed = args["fixed"] as? Bool ?? fixed
    zoom = args["zoom"] as? Double ?? zoom
    flash = args["flash"] as? String ?? flash
    ev = args["ev"] as? Double ?? ev
    wantsDepth = args["depth"] as? Bool ?? wantsDepth
    for name in ["focusAt", "lightAt", "locked", "ev"] {
      if let said = args[name] { places[name] = said }
    }
    hand.take(args)
  }

  /// The camera for what is wanted: the one that joins all lenses, or the one lens that is nearest.
  private func device() -> AVCaptureDevice? {
    if side == "front" {
      return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) ?? Self.devices(.front).first
    }
    if hand.ask.closeUp == "on", !fixed, zoom < 2, let near = Self.near() { return near }
    if !fixed, !hand.ask.holds, let joined = Self.joined() { return joined }
    let all = Self.devices(.back).sorted { Self.factor($0) < Self.factor($1) }
    return all.last { Self.factor($0) <= zoom + 0.001 } ?? all.first
  }

  private func start(_ done: @escaping (String?) -> Void) {
    guard wanted else { return done(nil) }
    tell("opening")
    guard let device = device() else { tell("missing"); return done(nil) }
    session.beginConfiguration()
    session.sessionPreset = .inputPriority
    session.automaticallyConfiguresCaptureDeviceForWideColor = false
    if input?.device != device {
      if let input { session.removeInput(input) }
      input = nil
      guard let new = try? AVCaptureDeviceInput(device: device), session.canAddInput(new) else {
        session.commitConfiguration()
        tell("failed")
        return done("input")
      }
      session.addInput(new)
      input = new
    }
    if !session.outputs.contains(feed), session.canAddOutput(feed) {
      session.addOutput(feed)
      feed.alwaysDiscardsLateVideoFrames = true
      feed.setSampleBufferDelegate(self, queue: frames)
    }
    if !session.outputs.contains(photos), session.canAddOutput(photos) { session.addOutput(photos) }
    choose(device)
    session.commitConfiguration()
    watch(device)
    apply(device)
    // Another lens knows nothing of what was asked before.
    light(device, places)
    hand.apply(device, all: true)
    offer(device)
    if !session.isRunning { session.startRunning() }
    tell(session.isRunning ? "running" : "failed")
    done(nil)
  }

  /// The format for photos: four to three, quick, and with the largest photos.
  private static func best(_ device: AVCaptureDevice) -> AVCaptureDevice.Format? {
    func worth(_ f: AVCaptureDevice.Format) -> Double {
      let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
      guard CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
        abs(Double(d.width) / Double(d.height) - 4.0 / 3.0) < 0.02
      else { return -1 }
      let fps = f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
      let photo = f.supportedMaxPhotoDimensions.map { Double($0.width) * Double($0.height) }.max() ?? 0
      // Enough for the screen and no more: larger ones only make the phone warm.
      let near = 1 - abs(Double(d.width) - 1920) / 6000
      return photo / 1e6 + (fps >= 60 ? 30 : 0) + near * 20
    }
    return device.formats.max { worth($0) < worth($1) }.flatMap { worth($0) > 0 ? $0 : nil }
  }

  private func choose(_ device: AVCaptureDevice) {
    prepared = hand.setUp
    guard let best = Self.best(device) else {
      session.sessionPreset = .photo
      return
    }
    guard (try? device.lockForConfiguration()) != nil else { return }
    device.activeFormat = best
    if best.supportedColorSpaces.contains(.sRGB) { device.activeColorSpace = .sRGB }
    let range = best.videoSupportedFrameRateRanges.max { $0.maxFrameRate < $1.maxFrameRate }
    if let range {
      device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: CMTimeScale(min(60, range.maxFrameRate)))
      // In the dark it may take its time.
      device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: CMTimeScale(max(24, range.minFrameRate)))
    }
    device.unlockForConfiguration()
    feed.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]

    // More than twelve megapixels are a choice of the person.
    if let size = hand.size(best) { photos.maxPhotoDimensions = size }
    if photos.isAppleProRAWSupported { photos.isAppleProRAWEnabled = hand.ask.joinedRaw }
    photos.maxPhotoQualityPrioritization = .quality
    if #available(iOS 17.0, *) {
      if photos.isZeroShutterLagSupported { photos.isZeroShutterLagEnabled = true }
      if photos.isResponsiveCaptureSupported { photos.isResponsiveCaptureEnabled = true }
      if photos.isFastCapturePrioritizationSupported { photos.isFastCapturePrioritizationEnabled = true }
    }
    #if compiler(>=6.2)
      if #available(iOS 26.0, *), photos.isDeferredStartSupported { photos.isDeferredStartEnabled = true }
    #endif
  }

  // MARK: setting

  func set(_ args: [String: Any]) {
    queue.async { [self] in
      take(args)
      guard wanted, let now = input?.device else { return }
      if let better = device(), better != now {
        long.stop(now)
        return start { _ in }
      }
      if prepared != hand.setUp {
        long.stop(now)
        return start { _ in }
      }
      apply(now)
      if let hold = args["hold"] as? Double {
        long.start(now, hold, live: live)
      } else {
        long.stop(now)
        light(now, args)
        hand.apply(now)
      }
      offer(now)
      send(["cut": cut(now)])
    }
  }

  private func apply(_ d: AVCaptureDevice) {
    guard (try? d.lockForConfiguration()) != nil else { return }
    // Seen from this device: 1 is the widest that it has.
    let own = zoom / Self.factor(d)
    // A lens of its own keeps its whole picture, for RAW. The rest is cut out by the engine.
    let ours = fixed && d.position == .back ? 1 : max(d.minAvailableVideoZoomFactor, min(own, min(d.maxAvailableVideoZoomFactor, 60)))
    if abs(d.videoZoomFactor - ours) > 0.001 { d.videoZoomFactor = ours }
    d.isSubjectAreaChangeMonitoringEnabled = true
    let torch: AVCaptureDevice.TorchMode = flash == "always" ? .on : .off
    if d.hasTorch, d.isTorchModeSupported(torch), d.torchMode != torch { d.torchMode = torch }
    d.unlockForConfiguration()
  }

  /// Focus and light at a place of the upright picture, 0 to 1.
  private func light(_ d: AVCaptureDevice, _ args: [String: Any]) {
    guard (try? d.lockForConfiguration()) != nil else { return }
    var place: CGPoint?
    defer {
      d.unlockForConfiguration()
      if args.keys.contains("lightAt") { hand.measure(place, d) }
    }
    let locked = args["locked"] as? Bool ?? false
    func spot(_ key: String) -> CGPoint? {
      guard let p = args[key] as? [Double], p.count == 2 else { return nil }
      let x = side == "front" ? 1 - p[0] : p[0]
      return CGPoint(x: p[1], y: 1 - x)
    }
    if args.keys.contains("focusAt") {
      let at = spot("focusAt")
      if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = at ?? CGPoint(x: 0.5, y: 0.5) }
      let mode: AVCaptureDevice.FocusMode = at == nil ? .continuousAutoFocus : .autoFocus
      if hand.ask.focus == nil, d.isFocusModeSupported(mode) { d.focusMode = mode }
    }
    if args.keys.contains("lightAt") {
      let at = spot("lightAt")
      if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = at ?? CGPoint(x: 0.5, y: 0.5) }
      let mode: AVCaptureDevice.ExposureMode = locked ? .autoExpose : .continuousAutoExposure
      if !hand.ask.light, d.isExposureModeSupported(mode) { d.exposureMode = mode }
      place = at
    }
    if let ev = args["ev"] as? Double {
      d.setExposureTargetBias(max(d.minExposureTargetBias, min(Float(ev), d.maxExposureTargetBias)))
    }
  }

  // MARK: states

  private func watch(_ d: AVCaptureDevice) {
    watched = [
      d.observe(\.systemPressureState) { [weak self] d, _ in
        let hot = d.systemPressureState.level == .serious || d.systemPressureState.level == .critical
        self?.send(["hot": hot])
      },
      d.observe(\.isAdjustingFocus) { [weak self] d, _ in self?.send(["focusing": d.isAdjustingFocus]) },
    ]
    if #available(iOS 17.0, *) {
      _ = turn(d)
      guard let held = coordinator as? AVCaptureDevice.RotationCoordinator else { return }
      watched.append(
        held.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] c, _ in
          let by = Int(c.videoRotationAngleForHorizonLevelCapture) / 90 - 1
          Senses.angle = Int(c.videoRotationAngleForHorizonLevelCapture)
          self?.send(["turned": ((d.position == .front ? by : -by) + 4) % 4])
        })
    }
  }

  private func tell(_ now: String) {
    status = now
    var more: [String: Any] = ["status": now]
    if let d = input?.device, now == "running" {
      let size = CMVideoFormatDescriptionGetDimensions(d.activeFormat.formatDescription)
      more["wide"] = Int(size.width)
      more["high"] = Int(size.height)
      // The sensors of phones lie on their side.
      more["quarters"] = 1
      more["cut"] = cut(d)
      more["lens"] = d.uniqueID
      more["raw"] = !photos.availableRawPhotoPixelFormatTypes.isEmpty
    }
    send(more)
  }

  /// Zoom that is left to the engine, because a lens of its own keeps its whole picture for RAW.
  private func cut(_ d: AVCaptureDevice) -> Double {
    fixed && d.position == .back ? max(1, zoom / Self.factor(d)) : 1
  }

  private func send(_ s: [String: Any]) {
    DispatchQueue.main.async { self.say?(s) }
  }

  private var lastNumbers = 0.0
  private var lastFollow = 0.0
  private func numbers() {
    let now = CACurrentMediaTime()
    guard now - lastFollow > 0.07 else { return }
    lastFollow = now
    // Four times a second is enough for the eye.
    let tells = now - lastNumbers > 0.25
    if tells { lastNumbers = now }
    queue.async { [self] in
      guard let d = input?.device, session.isRunning else { return }
      hand.follow(d)
      guard tells else { return }
      let iso = Double(d.iso)
      let shutter = d.exposureDuration.seconds
      send([
        "iso": iso, "shutter": shutter, "dark": iso > 1000 && shutter > 1 / 60, "aperture": Double(d.lensAperture),
        "pro": hand.now(d, zoom: zoom, factor: Self.factor),
      ])
    }
  }

  // MARK: by hand

  /// Measures white on what is in the middle. The answer comes on the main thread.
  func grey(_ middle: [Double], _ done: @escaping ([Double]?) -> Void) {
    queue.async { [self] in
      let said = input.flatMap { hand.grey($0.device, middle: middle) }
      DispatchQueue.main.async { done(said) }
    }
  }

  /// The cameras for the list on the camera button.
  func offer(_ names: [String], now: Int) {
    queue.async { [self] in
      offered = (names, now)
      if let d = input?.device, wanted { offer(d) }
    }
  }

  private func offer(_ d: AVCaptureDevice) {
    guard #available(iOS 18.0, *) else { return }
    let b = button as? CameraButton ?? CameraButton(session, queue) { [weak self] what, value in self?.send(["turn": what, "value": value]) }
    button = b
    let stops = side == "front" ? [1.0] : Self.devices(.back).map(Self.factor).sorted()
    let light = max(-4, d.minExposureTargetBias)...min(4, d.maxExposureTargetBias)
    b.fit(
      names: offered.names, now: offered.now, light: light, zoom: Float(stops.first ?? 1)...(side == "front" ? 3 : 15),
      stops: stops.map { Float($0) })
    b.show(light: ev, zoom: zoom)
  }

  /// Several photos with one press. `done` gets nil and "cannot" when this phone has no way to do it.
  func row(_ folder: String, _ steps: [[String: Any]], done: @escaping ([[String: Any]]?, String?) -> Void) {
    let tell = { (all: [[String: Any]]?, why: String?) in DispatchQueue.main.async { done(all, why) } }
    queue.async { [self] in
      guard session.isRunning, let d = input?.device else { return tell(nil, "closed") }
      guard running == nil, !steps.isEmpty else { return tell(nil, "busy") }
      let one = PhotoRow(photos, d, hand, queue, folder: folder, steps: steps, quarters: aim(d)) { [weak self] all, why in
        self?.running = nil
        tell(all, why)
      }
      running = one
      if !one.start() {
        running = nil
        tell(nil, "cannot")
      }
    }
  }

  @objc private func interrupted(_ n: Notification) {
    let why = (n.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int).flatMap { AVCaptureSession.InterruptionReason(rawValue: $0) }
    switch why {
    case .videoDeviceInUseByAnotherClient, .videoDeviceNotAvailableWithMultipleForegroundApps: queue.async { self.tell("taken") }
    default: break
    }
  }
  /// Something else is in front of the camera: a place that was tapped means nothing any more.
  @objc private func moved(_: Notification) { send(["moved": true]) }
  @objc private func resumed(_: Notification) { queue.async { if self.wanted { self.tell("running") } } }
  @objc private func failed(_ n: Notification) {
    queue.async {
      guard self.wanted else { return }
      // The media service of the system was started anew.
      self.session.startRunning()
      self.tell(self.session.isRunning ? "running" : "failed")
    }
  }

  // MARK: photo

  /// Takes a photo into a folder. `done` gets the names of the files, or an error.
  func photo(_ folder: String, raw: Bool, done: @escaping ([String: Any]?, String?) -> Void) {
    queue.async { [self] in
      guard session.isRunning, let d = input?.device else { return DispatchQueue.main.async { done(nil, "closed") } }
      let (settings, deep) = hand.settings(photos, d, raw: raw)
      let mode: AVCaptureDevice.FlashMode = flash == "on" ? .on : flash == "auto" ? .auto : .off
      if d.hasFlash, photos.supportedFlashModes.contains(mode) { settings.flashMode = mode }
      DepthFile.ask(photos, settings, session, wanted: wantsDepth)
      let shot = Shot(folder: URL(fileURLWithPath: folder), quarters: aim(d), deep: deep) { [weak self] files, why in
        self?.queue.async { self?.shots[settings.uniqueID] = nil }
        DispatchQueue.main.async { done(files, why) }
      }
      shots[settings.uniqueID] = shot
      photos.capturePhoto(with: settings, delegate: shot)
    }
  }

  /// Turns the next photo upright, and says how many quarters the phone is turned.
  private func aim(_ d: AVCaptureDevice) -> Int {
    let turned = turn(d)
    if let c = photos.connection(with: .video) {
      if #available(iOS 17.0, *) {
        if c.isVideoRotationAngleSupported(turned) { c.videoRotationAngle = turned }
      } else if c.isVideoOrientationSupported {
        c.videoOrientation = .portrait
      }
    }
    return (Int(turned) / 90 + 3) % 4
  }

  private var coordinator: Any?
  /// The angle that makes the horizon level in the photo, however the phone is held.
  private func turn(_ d: AVCaptureDevice) -> CGFloat {
    guard #available(iOS 17.0, *) else { return 90 }
    if (coordinator as? AVCaptureDevice.RotationCoordinator)?.device != d {
      coordinator = AVCaptureDevice.RotationCoordinator(device: d, previewLayer: nil)
    }
    return (coordinator as? AVCaptureDevice.RotationCoordinator)?.videoRotationAngleForHorizonLevelCapture ?? 90
  }

  func close(_ done: @escaping () -> Void) {
    queue.async { [self] in
      wanted = false
      watched = []
      long.stop(input?.device)
      if session.isRunning { session.stopRunning() }
      slot.lock()
      next = nil
      slot.unlock()
      tell("closed")
      done()
    }
  }

  // MARK: facts

  /// What this phone can do, for the hidden page. It answers whether a RAW photo goes together with Apple Log.
  func facts(_ done: @escaping ([String]) -> Void) {
    queue.async { [self] in
      var out: [String] = []
      let d = input?.device
      for device in Self.devices(.back) + Self.devices(.front) + [Self.joined()].compactMap({ $0 }) {
        out.append("\(device.localizedName): factor \(Self.factor(device)), \(device.formats.count) formats")
        for f in device.formats {
          let s = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
          let type = CMFormatDescriptionGetMediaSubType(f.formatDescription)
          let name = String(bytes: [24, 16, 8, 0].map { UInt8(type >> $0 & 255) }, encoding: .ascii) ?? "?"
          let fps = Int(f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
          let photo = f.supportedMaxPhotoDimensions.map { "\($0.width)x\($0.height)" }.joined(separator: " ")
          let spaces = f.supportedColorSpaces.map { Self.name($0) }.joined(separator: " ")
          out.append("  \(s.width)x\(s.height) \(name) \(fps) fps, photo \(photo), \(spaces)")
        }
      }
      if let d {
        let before = d.activeFormat
        var tried = 0
        for f in d.formats where Self.hasLog(f) && tried < 4 {
          tried += 1
          session.beginConfiguration()
          if (try? d.lockForConfiguration()) != nil {
            d.activeFormat = f
            if #available(iOS 17.0, *) { d.activeColorSpace = .appleLog }
            d.unlockForConfiguration()
          }
          session.commitConfiguration()
          let s = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
          out.append("Log at \(s.width)x\(s.height): RAW types \(photos.availableRawPhotoPixelFormatTypes)")
        }
        if tried == 0 { out.append("No format of the camera in use has Log.") }
        session.beginConfiguration()
        if (try? d.lockForConfiguration()) != nil {
          d.activeFormat = before
          d.unlockForConfiguration()
        }
        choose(d)
        session.commitConfiguration()
        out.append("In use: RAW types \(photos.availableRawPhotoPixelFormatTypes)")
      }
      DispatchQueue.main.async { done(out) }
    }
  }

  private static func hasLog(_ f: AVCaptureDevice.Format) -> Bool {
    if #available(iOS 17.0, *) { return f.supportedColorSpaces.contains(.appleLog) }
    return false
  }
  private static func name(_ s: AVCaptureColorSpace) -> String {
    if #available(iOS 17.0, *), s == .appleLog { return "Log" }
    switch s {
    case .sRGB: return "sRGB"
    case .P3_D65: return "P3"
    case .HLG_BT2020: return "HLG"
    default: return "space \(s.rawValue)"
    }
  }
}

// MARK: the feed

extension CameraSession: AVCaptureVideoDataOutputSampleBufferDelegate {
  /// Small on purpose: hand the frame over and return.
  func captureOutput(_: AVCaptureOutput, didOutput sample: CMSampleBuffer, from _: AVCaptureConnection) {
    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
    Senses.see(buffer)
    slot.lock()
    next = (buffer, false)
    let idle = !painting
    painting = true
    slot.unlock()
    numbers()
    if idle { paint.async { self.draw() } }
  }

  /// Draws the newest frame until there is none. A frame that came too early is skipped, never kept waiting.
  private func draw() {
    while true {
      slot.lock()
      guard let now = next else {
        painting = false
        slot.unlock()
        return
      }
      next = nil
      slot.unlock()
      autoreleasepool { screen?.draw(now.buffer, log: now.log) }
    }
  }
}

/// One press of the shutter until its files are whole on the disk.
private final class Shot: NSObject, AVCapturePhotoCaptureDelegate {
  private let folder: URL
  private let quarters: Int
  /// The RAW becomes a HEIF with 10 bits, and is not kept.
  private let deep: Bool
  private let done: ([String: Any]?, String?) -> Void
  private var files: [String: Any] = [:]
  private var why: String?

  init(folder: URL, quarters: Int, deep: Bool, done: @escaping ([String: Any]?, String?) -> Void) {
    self.folder = folder
    self.quarters = quarters
    self.deep = deep
    self.done = done
  }

  func photoOutput(_: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
    guard error == nil, let data = photo.fileDataRepresentation() else {
      why = error?.localizedDescription ?? "no data"
      return
    }
    if !photo.isRawPhoto { DepthFile.write(photo, folder) }
    if deep, photo.isRawPhoto, let whole = DeepPhoto.write(data, folder) {
      files["path"] = whole
      return
    }
    let jpeg = data.starts(with: [0xFF, 0xD8])
    let name = photo.isRawPhoto ? "original.dng" : jpeg ? "original.jpg" : "original.heic"
    do {
      try Files.save(data, folder.appendingPathComponent(name))
      files[photo.isRawPhoto ? "raw" : "path"] = folder.appendingPathComponent(name).path
    } catch {
      why = (error as NSError).code == NSFileWriteOutOfSpaceError ? "full" : error.localizedDescription
    }
  }

  func photoOutput(_: AVCapturePhotoOutput, didFinishCaptureFor _: AVCaptureResolvedPhotoSettings, error: Error?) {
    // A RAW alone is still a photo.
    if files["path"] == nil, let raw = files["raw"] { files["path"] = raw }
    files["quarters"] = quarters
    if files["path"] == nil { done(nil, why ?? error?.localizedDescription ?? "nothing came") } else { done(files, nil) }
  }
}

enum Files {
  /// Whole or not there: another name first, then onto the disk, then the right name.
  static func save(_ data: Data, _ url: URL) throws {
    let part = url.appendingPathExtension("part")
    try data.write(to: part)
    let f = try FileHandle(forWritingTo: part)
    try f.synchronize()
    try f.close()
    if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    try FileManager.default.moveItem(at: part, to: url)
  }
}
