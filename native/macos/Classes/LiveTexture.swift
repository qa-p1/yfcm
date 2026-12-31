import Accelerate
import CoreVideo
import FlutterMacOS
import Metal

/// The live picture as Flutter sees it. The engine draws into buffers that the screen shares, nothing goes through Dart.
final class LiveTexture: NSObject, FlutterTexture {
  let live: UInt32
  private(set) var id: Int64 = 0
  private weak var registry: FlutterTextureRegistry?
  private let device: MTLDevice?
  private var cache: CVMetalTextureCache?
  private var pool: CVPixelBufferPool?
  private var size = (wide: 0, high: 0)
  private let lock = NSLock()
  private var front: CVPixelBuffer?

  init(live: UInt32, registry: FlutterTextureRegistry) {
    self.live = live
    self.registry = registry
    device = yfcm_metal_device().map { Unmanaged<AnyObject>.fromOpaque($0).takeUnretainedValue() as? MTLDevice } ?? nil
    super.init()
    if let device { CVMetalTextureCacheCreate(nil, nil, device, nil, &cache) }
    id = registry.register(self)
    // The fake camera draws into memory.
    yfcm_live_tell(live, { user in
      guard let user else { return }
      Unmanaged<LiveTexture>.fromOpaque(user).takeUnretainedValue().takeFromMemory()
    }, Unmanaged.passUnretained(self).toOpaque())
  }

  func end() {
    yfcm_live_tell(live, nil, nil)
    registry?.unregisterTexture(id)
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    return front.map(Unmanaged.passRetained)
  }

  private func newBuffer() -> CVPixelBuffer? {
    var wide: UInt32 = 0
    var high: UInt32 = 0
    guard yfcm_live_size(live, &wide, &high) else { return nil }
    if pool == nil || size != (Int(wide), Int(high)) {
      size = (Int(wide), Int(high))
      let buffer: [CFString: Any] = [
        kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey: size.wide,
        kCVPixelBufferHeightKey: size.high,
        kCVPixelBufferIOSurfacePropertiesKey: [CFString: Any](),
        kCVPixelBufferMetalCompatibilityKey: true,
      ]
      pool = nil
      CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey: 3] as CFDictionary, buffer as CFDictionary, &pool)
      if let cache { CVMetalTextureCacheFlush(cache, 0) }
    }
    guard let pool else { return nil }
    var out: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
    return out
  }

  private func show(_ buffer: CVPixelBuffer) {
    lock.lock()
    front = buffer
    lock.unlock()
    registry?.textureFrameAvailable(id)
  }

  private func texture(_ buffer: CVPixelBuffer, _ plane: Int, _ format: MTLPixelFormat, target: Bool = false) -> CVMetalTexture? {
    guard let cache else { return nil }
    let planar = CVPixelBufferIsPlanar(buffer)
    let wide = planar ? CVPixelBufferGetWidthOfPlane(buffer, plane) : CVPixelBufferGetWidth(buffer)
    let high = planar ? CVPixelBufferGetHeightOfPlane(buffer, plane) : CVPixelBufferGetHeight(buffer)
    let usage: MTLTextureUsage = target ? [.renderTarget, .shaderRead] : [.shaderRead]
    var out: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(
      nil, cache, buffer, [kCVMetalTextureUsage: usage.rawValue] as CFDictionary, format, wide, high, plane, &out)
    return out
  }

  /// Draws a frame of the camera. Takes a few milliseconds and must not run in the callback of the camera.
  func draw(_ frame: CVPixelBuffer, log: Bool) {
    let format = CVPixelBufferGetPixelFormatType(frame)
    let deep = format == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
      || format == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange
      || format == kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange
    let full = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
      || format == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange
    let named = CVBufferCopyAttachment(frame, kCVImageBufferYCbCrMatrixKey, nil) as? String
    var matrix: UInt8 = 1
    if named == kCVImageBufferYCbCrMatrix_ITU_R_601_4 as String { matrix = 0 }
    if named == kCVImageBufferYCbCrMatrix_ITU_R_2020 as String { matrix = 2 }
    guard let out = newBuffer(),
      let y = texture(frame, 0, deep ? .r16Unorm : .r8Unorm),
      let c = texture(frame, 1, deep ? .rg16Unorm : .rg8Unorm),
      let o = texture(out, 0, .bgra8Unorm, target: true),
      let yt = CVMetalTextureGetTexture(y), let ct = CVMetalTextureGetTexture(c), let ot = CVMetalTextureGetTexture(o)
    else { return }
    func raw(_ t: MTLTexture) -> UnsafeMutableRawPointer { Unmanaged.passUnretained(t as AnyObject).toOpaque() }
    let drawn = withExtendedLifetime((y, c, o, yt, ct, ot)) {
      yfcm_live_metal(live, raw(yt), raw(ct), raw(ot), matrix, full, log, deep)
    }
    if drawn == 1 { show(out) }
  }

  private func takeFromMemory() {
    guard let out = newBuffer() else { return }
    CVPixelBufferLockBaseAddress(out, [])
    defer { CVPixelBufferUnlockBaseAddress(out, []) }
    var wide: UInt32 = 0
    var high: UInt32 = 0
    let need = yfcm_live_copy(live, nil, 0, &wide, &high)
    guard need > 0, Int(wide) == size.wide, Int(high) == size.high, let to = CVPixelBufferGetBaseAddress(out) else { return }
    var pixels = [UInt8](repeating: 0, count: need)
    guard yfcm_live_copy(live, &pixels, need, &wide, &high) == need, Int(wide) == size.wide, Int(high) == size.high else { return }
    pixels.withUnsafeMutableBytes { from in
      var a = vImage_Buffer(data: from.baseAddress, height: vImagePixelCount(high), width: vImagePixelCount(wide), rowBytes: Int(wide) * 4)
      var b = vImage_Buffer(data: to, height: vImagePixelCount(high), width: vImagePixelCount(wide), rowBytes: CVPixelBufferGetBytesPerRow(out))
      vImagePermuteChannels_ARGB8888(&a, &b, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags))
    }
    show(out)
  }
}
