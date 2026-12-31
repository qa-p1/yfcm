import AVFoundation

/// The camera button of new iPhones: a light press opens three sliders on it, camera, light and zoom. What is turned there
/// goes to Dart, which sets it like everything else, so that both sides always say the same. Everything is on the queue of
/// the session.
@available(iOS 18.0, *)
final class CameraButton: NSObject, AVCaptureSessionControlsDelegate {
  private let session: AVCaptureSession
  private let queue: DispatchQueue
  private let turned: (String, Double) -> Void
  private var cameras: AVCaptureIndexPicker?
  private var light: AVCaptureSlider?
  private var zoom: AVCaptureSlider?
  private var names: [String] = []
  private var ranges: [ClosedRange<Float>] = []

  init(_ session: AVCaptureSession, _ queue: DispatchQueue, _ turned: @escaping (String, Double) -> Void) {
    self.session = session
    self.queue = queue
    self.turned = turned
  }

  /// Makes the sliders for the camera in use. `stops` are its lenses. It must not be called between beginConfiguration and
  /// commitConfiguration.
  func fit(names: [String], now: Int, light: ClosedRange<Float>, zoom: ClosedRange<Float>, stops: [Float]) {
    guard session.supportsControls else { return }
    if names == self.names, ranges == [light, zoom] {
      if let cameras, now >= 0, now < names.count, cameras.selectedIndex != now { cameras.selectedIndex = now }
      return
    }
    self.names = names
    ranges = [light, zoom]
    if session.controlsDelegate == nil { session.setControlsDelegate(self, queue: queue) }
    session.beginConfiguration()
    defer { session.commitConfiguration() }
    for old in session.controls { session.removeControl(old) }
    cameras = nil
    self.light = nil
    self.zoom = nil
    if names.count > 1 {
      let list = AVCaptureIndexPicker("Camera", symbolName: "camera.filters", localizedIndexTitles: names)
      list.setActionQueue(queue) { [weak self] i in self?.turned("camera", Double(i)) }
      if add(list) {
        if now >= 0, now < names.count { list.selectedIndex = now }
        cameras = list
      }
    }
    if light.lowerBound < light.upperBound {
      let slider = AVCaptureSlider("Light", symbolName: "plusminus.circle", in: light)
      slider.prominentValues = [0]
      slider.setActionQueue(queue) { [weak self] v in self?.turned("light", Double(v)) }
      if add(slider) { self.light = slider }
    }
    if zoom.lowerBound < zoom.upperBound {
      let slider = AVCaptureSlider("Zoom", symbolName: "plus.magnifyingglass", in: zoom)
      slider.localizedValueFormat = "%@×"
      slider.prominentValues = stops.filter { zoom.contains($0) }
      slider.setActionQueue(queue) { [weak self] v in self?.turned("zoom", Double(v)) }
      if add(slider) { self.zoom = slider }
    }
  }

  private func add(_ one: AVCaptureControl) -> Bool {
    guard session.controls.count < session.maxControlsCount, session.canAddControl(one) else { return false }
    session.addControl(one)
    return true
  }

  /// The sliders stand where the picture is, also when it was changed on the screen.
  func show(light ev: Double, zoom at: Double) {
    if let light, ranges.count == 2 {
      let v = max(ranges[0].lowerBound, min(Float(ev), ranges[0].upperBound))
      if abs(light.value - v) > 0.01 { light.value = v }
    }
    if let zoom, ranges.count == 2 {
      let v = max(ranges[1].lowerBound, min(Float(at), ranges[1].upperBound))
      if abs(zoom.value - v) > 0.005 { zoom.value = v }
    }
  }

  func sessionControlsDidBecomeActive(_: AVCaptureSession) {}
  func sessionControlsWillEnterFullscreenAppearance(_: AVCaptureSession) {}
  func sessionControlsWillExitFullscreenAppearance(_: AVCaptureSession) {}
  func sessionControlsDidBecomeInactive(_: AVCaptureSession) {}
}
