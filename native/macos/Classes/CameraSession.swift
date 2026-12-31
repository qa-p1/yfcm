import AVFoundation
import CoreMedia

/// A camera of a Mac: the one above the screen, one with a cable, or an iPhone nearby. Everything about it runs on its own queue.
final class CameraSession: NSObject {
  /// Tells Dart what happens. Called on the main thread.
  var say: (([String: Any]) -> Void)?
  /// A camera came or went. Called on the main thread.
  var changed: (() -> Void)?
  var texture: ((UInt32) -> LiveTexture?)?

  private let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "yfcm.session", qos: .userInitiated)
  private let frames = DispatchQueue(label: "yfcm.frames", qos: .userInteractive)
  private let paint = DispatchQueue(label: "yfcm.paint", qos: .userInteractive)
  private let photos = AVCapturePhotoOutput()
  private let feed = AVCaptureVideoDataOutput()
  private var input: AVCaptureDeviceInput?
  private var live: UInt32 = 0
  private var wanted = false
  private var shots: [Int64: Shot] = [:]

  // What Dart asked for.
  private var id = ""
  private var zoom = 1.0

  // Written on `frames`, read on `paint`.
  private let slot = NSLock()
  private var next: CVPixelBuffer?
  private var painting = false
  private weak var screen: LiveTexture?

  // Lives as long as the app, so that it hears of cameras that come and go.
  private let search = AVCaptureDevice.DiscoverySession(deviceTypes: CameraSession.kinds, mediaType: .video, position: .unspecified)
  private var watching: NSKeyValueObservation?

  private static var kinds: [AVCaptureDevice.DeviceType] {
    if #available(macOS 14.0, *) { return [.builtInWideAngleCamera, .continuityCamera, .external] }
    return [.builtInWideAngleCamera, .externalUnknown]
  }

  override init() {
    super.init()
    watching = search.observe(\.devices) { [weak self] _, _ in
      DispatchQueue.main.async { self?.changed?() }
      self?.queue.async { self?.lost() }
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(failed(_:)), name: .AVCaptureSessionRuntimeError, object: session)
  }

  // MARK: lenses

  func lenses() -> [[String: Any]] {
    search.devices.map { d in
      // A Mac gives no hand on the light of its cameras.
      ["id": d.uniqueID, "name": d.localizedName, "side": "outside", "factor": 1.0, "maxZoom": 4.0, "light": false]
    }
  }

  // MARK: opening

  func open(_ args: [String: Any], done: @escaping (String?) -> Void) {
    queue.async { [self] in
      live = UInt32(args["live"] as? Int ?? 0)
      id = args["lens"] as? String ?? ""
      zoom = args["zoom"] as? Double ?? 1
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

  private func start(_ done: @escaping (String?) -> Void) {
    guard wanted else { return done(nil) }
    tell("opening")
    guard let device = search.devices.first(where: { $0.uniqueID == id }) ?? AVCaptureDevice(uniqueID: id) else {
      tell("missing")
      return done(nil)
    }
    session.beginConfiguration()
    if input?.device != device {
      if let input { session.removeInput(input) }
      input = nil
      guard let new = try? AVCaptureDeviceInput(device: device), session.canAddInput(new) else {
        session.commitConfiguration()
        tell("failed")
        return done(nil)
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

    // The session of a Mac puts back its own format when it starts, unless the device is held during it.
    let held = (try? device.lockForConfiguration()) != nil
    if held { choose(device) }
    session.commitConfiguration()
    if !session.isRunning { session.startRunning() }
    if held { device.unlockForConfiguration() }
    tell(session.isRunning ? "running" : "failed")
    done(nil)
  }

  /// The format with the largest photos that still moves well. The live picture gets a smaller copy of it.
  private func choose(_ device: AVCaptureDevice) {
    func size(_ f: AVCaptureDevice.Format) -> CMVideoDimensions { CMVideoFormatDescriptionGetDimensions(f.formatDescription) }
    func quick(_ f: AVCaptureDevice.Format) -> Double { f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0 }
    func worth(_ f: AVCaptureDevice.Format) -> Double {
      let s = size(f)
      return Double(s.width) * Double(s.height) / 1e6 + (quick(f) >= 24 ? 1000 : 0) + (quick(f) >= 29 ? 0.5 : 0)
    }
    guard let best = device.formats.max(by: { worth($0) < worth($1) }) else { return }
    device.activeFormat = best
    // Thirty pictures in a second. The camera knows only its own numbers and stops the app with any other.
    let ranges = best.videoSupportedFrameRateRanges
    if let range = ranges.min(by: { abs($0.maxFrameRate - 30) < abs($1.maxFrameRate - 30) }) {
      device.activeVideoMinFrameDuration = range.minFrameDuration
    }

    let s = size(best)
    let by = min(1, 1920 / Double(max(s.width, s.height, 1)))
    feed.videoSettings = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
      kCVPixelBufferWidthKey as String: Int(Double(s.width) * by / 2) * 2,
      kCVPixelBufferHeightKey as String: Int(Double(s.height) * by / 2) * 2,
      kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
    if let largest = best.supportedMaxPhotoDimensions.max(by: { $0.width < $1.width }) { photos.maxPhotoDimensions = largest }
    photos.maxPhotoQualityPrioritization = .balanced
  }

  /// For long light: a camera that changes its light or its focus in the middle would leave a step in the picture.
  private func hold(_ on: Bool) {
    guard on != held, let d = input?.device, (try? d.lockForConfiguration()) != nil else { return }
    held = on
    let light: AVCaptureDevice.ExposureMode = on ? .locked : .continuousAutoExposure
    let white: AVCaptureDevice.WhiteBalanceMode = on ? .locked : .continuousAutoWhiteBalance
    let focus: AVCaptureDevice.FocusMode = on ? .locked : .continuousAutoFocus
    if d.isExposureModeSupported(light) { d.exposureMode = light }
    if d.isWhiteBalanceModeSupported(white) { d.whiteBalanceMode = white }
    if d.isFocusModeSupported(focus) { d.focusMode = focus }
    d.unlockForConfiguration()
  }
  private var held = false

  func set(_ args: [String: Any]) {
    queue.async { [self] in
      zoom = args["zoom"] as? Double ?? zoom
      hold(args["hold"] is Double)
      // The engine cuts. No camera of a Mac has a zoom that is better.
      send(["cut": max(1, zoom)])
    }
  }

  // MARK: states

  private func tell(_ now: String) {
    var more: [String: Any] = ["status": now]
    if let d = input?.device, now == "running" {
      let size = CMVideoFormatDescriptionGetDimensions(d.activeFormat.formatDescription)
      more["wide"] = Int(size.width)
      more["high"] = Int(size.height)
      more["quarters"] = 0
      more["cut"] = max(1, zoom)
      more["raw"] = false
    }
    send(more)
  }

  private func send(_ s: [String: Any]) {
    DispatchQueue.main.async { self.say?(s) }
  }

  /// The camera in use was pulled out.
  private func lost() {
    guard wanted, let now = input, !now.device.isConnected else { return }
    stop()
    session.removeInput(now)
    input = nil
    tell("missing")
  }

  @objc private func failed(_ n: Notification) {
    let code = (n.userInfo?[AVCaptureSessionErrorKey] as? AVError)?.code
    queue.async {
      guard self.wanted else { return }
      switch code {
      case .deviceInUseByAnotherApplication, .deviceAlreadyUsedByAnotherSession: self.tell("taken")
      case .deviceNotConnected, .deviceWasDisconnected: self.tell("missing")
      default: self.tell("failed")
      }
    }
  }

  // MARK: photo

  /// Takes a photo into a folder. `done` gets the names of the files, or an error.
  func photo(_ folder: String, done: @escaping ([String: Any]?, String?) -> Void) {
    queue.async { [self] in
      guard session.isRunning, let c = photos.connection(with: .video), c.isActive, c.isEnabled else {
        return DispatchQueue.main.async { done(nil, "closed") }
      }
      let codec: AVVideoCodecType = photos.availablePhotoCodecTypes.contains(.hevc) ? .hevc : .jpeg
      let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: codec])
      settings.photoQualityPrioritization = .balanced
      let largest = photos.maxPhotoDimensions
      if largest.width > 0, largest.height > 0 { settings.maxPhotoDimensions = largest }
      let number = settings.uniqueID
      let shot = Shot(folder: URL(fileURLWithPath: folder)) { [weak self] files, why in
        self?.queue.async { self?.shots[number] = nil }
        DispatchQueue.main.async { done(files, why) }
      }
      shots[number] = shot
      photos.capturePhoto(with: settings, delegate: shot)
    }
  }

  private func stop() {
    if session.isRunning { session.stopRunning() }
    slot.lock()
    next = nil
    slot.unlock()
  }

  func close(_ done: @escaping () -> Void) {
    queue.async { [self] in
      wanted = false
      hold(false)
      stop()
      tell("closed")
      done()
    }
  }

  // MARK: facts

  /// What the cameras of this Mac can do, for the hidden page.
  func facts(_ done: @escaping ([String]) -> Void) {
    queue.async { [self] in
      var out: [String] = []
      for d in search.devices {
        out.append("\(d.localizedName): \(d.formats.count) formats")
        for f in d.formats {
          let s = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
          let type = CMFormatDescriptionGetMediaSubType(f.formatDescription)
          let letters: [UInt8] = [24, 16, 8, 0].map { UInt8((type >> UInt32($0)) & 255) }
          let name = String(bytes: letters, encoding: .ascii) ?? "?"
          let fps = Int(f.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0)
          let photo = f.supportedMaxPhotoDimensions.map { "\($0.width)x\($0.height)" }.joined(separator: " ")
          out.append("  \(s.width)x\(s.height) \(name) \(fps) fps, photo \(photo)")
        }
      }
      DispatchQueue.main.async { done(out) }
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
    next = buffer
    let idle = !painting
    painting = true
    slot.unlock()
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
      autoreleasepool { screen?.draw(now, log: false) }
    }
  }
}

/// One press of the shutter until its file is whole on the disk.
private final class Shot: NSObject, AVCapturePhotoCaptureDelegate {
  private let folder: URL
  private let done: ([String: Any]?, String?) -> Void
  private var path: String?
  private var why: String?

  init(folder: URL, done: @escaping ([String: Any]?, String?) -> Void) {
    self.folder = folder
    self.done = done
  }

  func photoOutput(_: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
    guard error == nil, let data = photo.fileDataRepresentation() else {
      why = error?.localizedDescription ?? "no data"
      return
    }
    let jpeg = data.starts(with: [0xFF, 0xD8])
    let url = folder.appendingPathComponent(jpeg ? "original.jpg" : "original.heic")
    do {
      try Files.save(data, url)
      path = url.path
    } catch {
      why = (error as NSError).code == NSFileWriteOutOfSpaceError ? "full" : error.localizedDescription
    }
  }

  func photoOutput(_: AVCapturePhotoOutput, didFinishCaptureFor _: AVCaptureResolvedPhotoSettings, error: Error?) {
    if let path { done(["path": path, "quarters": 0], nil) } else { done(nil, why ?? error?.localizedDescription ?? "nothing came") }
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
