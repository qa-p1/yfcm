import AVFoundation

/// Several photos with one press, each with its own light or its own distance. Everything runs on the queue of the session.
final class PhotoRow: NSObject, AVCapturePhotoCaptureDelegate {
  private let photos: AVCapturePhotoOutput
  private let device: AVCaptureDevice
  private let hand: ProControls
  private let queue: DispatchQueue
  private let folder: URL
  private let steps: [(ev: Double, focus: Double?)]
  private let quarters: Int
  private let done: ([[String: Any]]?, String?) -> Void

  /// Written on the queue of the photos and read on ours, one after the other.
  private let lock = NSLock()
  private var files: [Int: String] = [:]
  private var why: String?
  private var began = 0
  /// Light and focus as they were, for the end.
  private var held = false

  init(
    _ photos: AVCapturePhotoOutput, _ device: AVCaptureDevice, _ hand: ProControls, _ queue: DispatchQueue, folder: String,
    steps: [[String: Any]], quarters: Int, done: @escaping ([[String: Any]]?, String?) -> Void
  ) {
    self.photos = photos
    self.device = device
    self.hand = hand
    self.queue = queue
    self.folder = URL(fileURLWithPath: folder)
    self.steps = steps.map { ($0["ev"] as? Double ?? 0, $0["focus"] as? Double) }
    self.quarters = quarters
    self.done = done
  }

  /// False when this phone cannot do it with one press.
  func start() -> Bool {
    if steps.contains(where: { $0.focus != nil }) {
      guard device.isLockingFocusWithCustomLensPositionSupported else { return false }
      if (try? device.lockForConfiguration()) != nil {
        // The light must not change on the way from near to far.
        if device.exposureMode == .continuousAutoExposure, device.isExposureModeSupported(.locked) {
          device.exposureMode = .locked
          held = true
        }
        device.unlockForConfiguration()
      }
      focus(0)
    } else {
      guard photos.maxBracketedCapturePhotoCount >= 2 else { return false }
      light()
    }
    return true
  }

  // MARK: light

  /// The next ones. A phone takes only a few without a stop.
  private func light() {
    let many = min(photos.maxBracketedCapturePhotoCount, steps.count - began)
    let part = steps[began..<(began + many)]
    let f = device.activeFormat
    let settings: [AVCaptureBracketedStillImageSettings]
    if device.exposureMode == .custom {
      // Held by hand: first the time changes, and what is left goes into the ISO.
      settings = part.map { step in
        let want = device.exposureDuration.seconds * pow(2, step.ev)
        let time = max(f.minExposureDuration.seconds, min(want, f.maxExposureDuration.seconds))
        let iso = max(f.minISO, min(device.iso * Float(want / time), f.maxISO))
        let exact = CMTime(seconds: time, preferredTimescale: 1_000_000_000)
        return AVCaptureManualExposureBracketedStillImageSettings.manualExposureSettings(
          exposureDuration: CMTimeMaximum(f.minExposureDuration, CMTimeMinimum(f.maxExposureDuration, exact)), iso: iso)
      }
    } else {
      settings = part.map { step in
        let bias = device.exposureTargetBias + Float(step.ev)
        return AVCaptureAutoExposureBracketedStillImageSettings.autoExposureSettings(
          exposureTargetBias: max(device.minExposureTargetBias, min(bias, device.maxExposureTargetBias)))
      }
    }
    let s = AVCapturePhotoBracketSettings(rawPixelFormatType: 0, processedFormat: hand.codec(photos), bracketedSettings: settings)
    s.photoQualityPrioritization = .speed
    s.maxPhotoDimensions = hand.small(photos, device)
    photos.capturePhoto(with: s, delegate: self)
  }

  // MARK: distance

  private func focus(_ i: Int) {
    guard let near = steps[i].focus, (try? device.lockForConfiguration()) != nil else { return take(i) }
    device.setFocusModeLocked(lensPosition: Float(max(0, min(1 - near, 1)))) { [weak self] _ in
      // It is told when the lens has arrived.
      self?.queue.async { self?.take(i) }
    }
    device.unlockForConfiguration()
  }

  private func take(_ i: Int) {
    let s = AVCapturePhotoSettings(format: hand.codec(photos))
    s.photoQualityPrioritization = .speed
    s.maxPhotoDimensions = hand.small(photos, device)
    photos.capturePhoto(with: s, delegate: self)
  }

  // MARK: files

  func photoOutput(_: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
    guard error == nil, let data = photo.fileDataRepresentation() else {
      lock.lock()
      why = error?.localizedDescription ?? "no data"
      lock.unlock()
      return
    }
    lock.lock()
    let i = began + max(photo.sequenceCount, 1) - 1
    lock.unlock()
    let end = data.starts(with: [0xFF, 0xD8]) ? "jpg" : "heic"
    let url = folder.appendingPathComponent("\(i == 0 ? "original" : "\(i + 1)").\(end)")
    var failed: String?
    do {
      try Files.save(data, url)
    } catch {
      failed = (error as NSError).code == NSFileWriteOutOfSpaceError ? "full" : error.localizedDescription
    }
    lock.lock()
    if let failed { why = failed } else { files[i] = url.path }
    lock.unlock()
  }

  func photoOutput(_: AVCapturePhotoOutput, didFinishCaptureFor settings: AVCaptureResolvedPhotoSettings, error: Error?) {
    queue.async { [self] in
      lock.lock()
      let many = steps[began].focus != nil ? 1 : min(photos.maxBracketedCapturePhotoCount, steps.count - began)
      began += many
      let whole = (0..<began).allSatisfy { files[$0] != nil }
      let reason = why ?? error?.localizedDescription ?? "nothing came"
      lock.unlock()
      if !whole { return end(reason) }
      if began >= steps.count { return end(nil) }
      if steps[began].focus != nil { focus(began) } else { light() }
    }
  }

  private func end(_ reason: String?) {
    if steps.contains(where: { $0.focus != nil }), (try? device.lockForConfiguration()) != nil {
      if held, device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
      if hand.ask.focus == nil, device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
      device.unlockForConfiguration()
      hand.apply(device, all: true)
    }
    if let reason { return done(nil, reason) }
    let all: [[String: Any]] = steps.indices.map { i in ["path": files[i] ?? "", "quarters": quarters] }
    done(all, nil)
  }
}
