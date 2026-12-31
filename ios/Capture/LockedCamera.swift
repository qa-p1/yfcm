import AVFoundation
import AVKit
import CoreImage
import MetalKit
import SwiftUI
import UIKit

/// What the camera of the Lock Screen can do. The system gives it no network, no folder of the app and little time, so it only
/// shows, takes and writes. States are read and written on the main thread, the session lives on a queue of its own.
final class LockedCamera: NSObject, ObservableObject, @unchecked Sendable {
  @Published private(set) var name = "yfcm"
  @Published private(set) var said: String?
  @Published private(set) var last: UIImage?
  @Published private(set) var blink = false
  @Published private(set) var zooms: [Double] = []
  @Published private(set) var zoomed = 1.0

  /// Set by the view that draws. Called on the main thread.
  var show: ((CIImage) -> Void)?

  private let session = AVCaptureSession()
  private let queue = DispatchQueue(label: "yfcm.locked", qos: .userInitiated)
  private let frames = DispatchQueue(label: "yfcm.locked.frames", qos: .userInteractive)
  private let photos = AVCapturePhotoOutput()
  private let feed = AVCaptureVideoDataOutput()
  private var input: AVCaptureDeviceInput?
  private var rotation: AVCaptureDevice.RotationCoordinator?
  private var watched: [NSKeyValueObservation] = []
  private var front = false
  private var usual = 1.0
  private var folder: URL?
  private var id = ""
  private var number = 0
  /// Made before the session starts and only read after that.
  private var look: CIFilter?

  @MainActor
  func start(_ folder: URL) async {
    self.folder = folder
    if let now = try? await CaptureIntent.appContext {
      id = now.id
      name = now.name
      look = now.cube.flatMap(Self.filter)
    }
    // Without the right to the camera the system unlocks the phone and opens the app, which asks for it.
    guard await AVCaptureDevice.requestAccess(for: .video) else {
      said = "Allow the camera in yfcm first."
      return
    }
    queue.async { self.run() }
  }

  func stop() {
    queue.async { if self.session.isRunning { self.session.stopRunning() } }
  }

  /// Three bytes for each corner, red first, become the four numbers that the system wants.
  private static func filter(_ cube: Data) -> CIFilter? {
    let steps = LockedLook.steps
    guard cube.count == steps * steps * steps * 3 else { return nil }
    let bytes = [UInt8](cube)
    var all: [Float] = []
    all.reserveCapacity(steps * steps * steps * 4)
    for i in stride(from: 0, to: bytes.count, by: 3) {
      all += [Float(bytes[i]) / 255, Float(bytes[i + 1]) / 255, Float(bytes[i + 2]) / 255, 1]
    }
    let data = all.withUnsafeBufferPointer { Data(buffer: $0) }
    return CIFilter(
      name: "CIColorCubeWithColorSpace",
      parameters: [
        "inputCubeDimension": steps, "inputCubeData": data,
        "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
      ])
  }

  // MARK: on the queue

  private func device() -> AVCaptureDevice? {
    if front { return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) }
    let kinds: [AVCaptureDevice.DeviceType] = [
      .builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera,
    ]
    return AVCaptureDevice.DiscoverySession(deviceTypes: kinds, mediaType: .video, position: .back).devices.first
  }

  private func run() {
    guard let device = device(), let new = try? AVCaptureDeviceInput(device: device) else {
      return tell("No camera was found.")
    }
    session.beginConfiguration()
    session.sessionPreset = .photo
    if let input { session.removeInput(input) }
    input = nil
    guard session.canAddInput(new) else {
      session.commitConfiguration()
      return tell("The camera is used by another app.")
    }
    session.addInput(new)
    input = new
    if !session.outputs.contains(feed), session.canAddOutput(feed) {
      session.addOutput(feed)
      feed.alwaysDiscardsLateVideoFrames = true
      feed.setSampleBufferDelegate(self, queue: frames)
    }
    if !session.outputs.contains(photos), session.canAddOutput(photos) { session.addOutput(photos) }
    // Twelve megapixels are enough here, and quick.
    let sizes = device.activeFormat.supportedMaxPhotoDimensions
    if let size = sizes.first(where: { Int($0.width) * Int($0.height) >= 12_000_000 }) ?? sizes.last {
      photos.maxPhotoDimensions = size
    }
    if let c = feed.connection(with: .video), c.isVideoMirroringSupported {
      c.automaticallyAdjustsVideoMirroring = false
      c.isVideoMirrored = front
    }
    session.commitConfiguration()

    let turned = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
    rotation = turned
    watched = [
      turned.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] c, _ in
        let angle = c.videoRotationAngleForHorizonLevelPreview
        self?.queue.async { self?.level(angle) }
      }
    ]
    lenses(device)
    if !session.isRunning { session.startRunning() }
    tell(session.isRunning ? nil : "The camera is used by another app.")
  }

  private func level(_ angle: CGFloat) {
    guard let c = feed.connection(with: .video), c.isVideoRotationAngleSupported(angle) else { return }
    c.videoRotationAngle = angle
  }

  /// The lenses that this camera changes between by itself, as numbers that people know.
  private func lenses(_ d: AVCaptureDevice) {
    let wide = d.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
    let steps = d.virtualDeviceSwitchOverVideoZoomFactors.map { $0.doubleValue }
    // With a very wide lens the usual one begins at the first step.
    usual = wide ? steps.first ?? 1 : 1
    let own = usual
    let all: [Double] = d.isVirtualDevice ? ([1] + steps).map { ($0 / own * 10).rounded() / 10 } : [1]
    aim(1)
    DispatchQueue.main.async {
      self.zooms = all
      self.zoomed = 1
    }
  }

  private func aim(_ z: Double) {
    guard let d = input?.device, (try? d.lockForConfiguration()) != nil else { return }
    d.videoZoomFactor = max(d.minAvailableVideoZoomFactor, min(z * usual, d.maxAvailableVideoZoomFactor))
    d.unlockForConfiguration()
  }

  private func tell(_ what: String?) {
    DispatchQueue.main.async { self.said = what }
  }

  // MARK: buttons, on the main thread

  func turn() {
    queue.async {
      self.front.toggle()
      self.run()
    }
  }

  func zoom(to z: Double) {
    zoomed = z
    queue.async { self.aim(z) }
  }

  func shoot() {
    guard said == nil else { return }
    queue.async { [self] in
      guard session.isRunning else { return }
      let kind: AVVideoCodecType = photos.availablePhotoCodecTypes.contains(.hevc) ? .hevc : .jpeg
      let how = AVCapturePhotoSettings(format: [AVVideoCodecKey: kind])
      how.maxPhotoDimensions = photos.maxPhotoDimensions
      if photos.supportedFlashModes.contains(.auto) { how.flashMode = .auto }
      let angle = rotation?.videoRotationAngleForHorizonLevelCapture ?? 90
      if let c = photos.connection(with: .video), c.isVideoRotationAngleSupported(angle) { c.videoRotationAngle = angle }
      photos.capturePhoto(with: how, delegate: self)
    }
  }
}

extension LockedCamera: AVCapturePhotoCaptureDelegate {
  func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor settings: AVCaptureResolvedPhotoSettings) {
    DispatchQueue.main.async {
      self.blink = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { withAnimation(.easeOut(duration: 0.16)) { self.blink = false } }
    }
  }

  func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
    let data = error == nil ? photo.fileDataRepresentation() : nil
    let small = data.flatMap { UIImage(data: $0)?.preparingThumbnail(of: CGSize(width: 192, height: 192)) }
    DispatchQueue.main.async { [self] in
      guard let data, let folder else { return failed() }
      number += 1
      // The app reads the camera out of the name. `Extras.swift` knows it.
      let camera = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
      let ending = data.starts(with: [0xFF, 0xD8]) ? "jpg" : "heic"
      let time = Int(Date().timeIntervalSince1970 * 1000)
      do {
        let file = folder.appendingPathComponent("\(camera)@\(time)-\(number).\(ending)")
        try data.write(to: file, options: .atomic)
        last = small
      } catch {
        failed()
      }
    }
  }

  private func failed() {
    said = "This photo could not be kept."
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.said = nil }
  }
}

extension LockedCamera: AVCaptureVideoDataOutputSampleBufferDelegate {
  func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
    guard let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
    var picture = CIImage(cvPixelBuffer: pixels)
    if let look {
      look.setValue(picture, forKey: kCIInputImageKey)
      picture = look.outputImage ?? picture
    }
    let ready = picture
    DispatchQueue.main.async { self.show?(ready) }
  }
}

/// Draws the frames, and listens to the volume buttons and the button of the camera. The system ends a camera on the Lock
/// Screen that does not.
struct LivePicture: UIViewRepresentable {
  let camera: LockedCamera

  func makeUIView(context: Context) -> LiveView {
    let view = LiveView(frame: .zero, device: MTLCreateSystemDefaultDevice())
    camera.show = { [weak view] in view?.show($0) }
    let press = AVCaptureEventInteraction { [weak camera] event in
      if event.phase == .ended { camera?.shoot() }
    }
    view.addInteraction(press)
    return view
  }

  func updateUIView(_ view: LiveView, context: Context) {}
}

final class LiveView: MTKView, MTKViewDelegate {
  private var picture: CIImage?
  private lazy var line = device?.makeCommandQueue()
  private lazy var context = device.map { CIContext(mtlDevice: $0, options: [.cacheIntermediates: false]) }

  override init(frame: CGRect, device: MTLDevice?) {
    super.init(frame: frame, device: device)
    // Core Image writes into it as a computer does and not as a painter.
    framebufferOnly = false
    isPaused = true
    enableSetNeedsDisplay = true
    delegate = self
    isAccessibilityElement = false
  }

  @available(*, unavailable) required init(coder: NSCoder) { fatalError("made in code only") }

  func show(_ image: CIImage) {
    picture = image
    setNeedsDisplay()
  }

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

  func draw(in view: MTKView) {
    guard let picture, let context, let now = currentDrawable, let work = line?.makeCommandBuffer() else { return }
    let to = CGRect(origin: .zero, size: drawableSize), from = picture.extent
    guard from.width > 0, from.height > 0, to.width > 0 else { return }
    // Fills the whole view.
    let by = max(to.width / from.width, to.height / from.height)
    let placed =
      picture
      .transformed(by: CGAffineTransform(translationX: -from.midX, y: -from.midY))
      .transformed(by: CGAffineTransform(scaleX: by, y: by))
      .transformed(by: CGAffineTransform(translationX: to.midX, y: to.midY))
    context.render(
      placed, to: now.texture, commandBuffer: work, bounds: to,
      colorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())
    work.present(now)
    work.commit()
  }
}
