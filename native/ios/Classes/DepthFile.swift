import AVFoundation
import ImageIO
import UniformTypeIdentifiers

/// How far away things are, as a phone with two cameras or a depth sensor knows it.
enum DepthFile {
  static let name = "depth-raw.png"

  /// Asks for depth with one photo, where the camera that is in use has it. A RAW photo comes without.
  static func ask(_ photos: AVCapturePhotoOutput, _ s: AVCapturePhotoSettings, _ session: AVCaptureSession, wanted: Bool) {
    guard wanted, s.rawPhotoPixelFormatType == 0, photos.isDepthDataDeliverySupported else { return }
    if !photos.isDepthDataDeliveryEnabled {
      session.beginConfiguration()
      photos.isDepthDataDeliveryEnabled = true
      session.commitConfiguration()
    }
    guard photos.isDepthDataDeliveryEnabled else { return }
    s.isDepthDataDeliveryEnabled = true
    // It lies beside the photo and never inside of it, so it is not shared by accident.
    s.embedsDepthDataInPhoto = false
  }

  /// Writes a small grey picture, upright as the photo, in which near is white. Without it the photo is still whole.
  static func write(_ photo: AVCapturePhoto, _ folder: URL) {
    guard var depth = photo.depthData else { return }
    let said = (photo.metadata[kCGImagePropertyOrientation as String] as? NSNumber)?.uint32Value ?? 1
    if let way = CGImagePropertyOrientation(rawValue: said) { depth = depth.applyingExifOrientation(way) }
    let map = depth.converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32).depthDataMap
    CVPixelBufferLockBaseAddress(map, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(map) else { return }
    let wide = CVPixelBufferGetWidth(map), high = CVPixelBufferGetHeight(map), line = CVPixelBufferGetBytesPerRow(map)
    guard wide > 0, high > 0 else { return }
    var far = Float.greatestFiniteMagnitude, near = -Float.greatestFiniteMagnitude
    var all = [Float](repeating: 0, count: wide * high)
    for y in 0..<high {
      let row = base.advanced(by: y * line).assumingMemoryBound(to: Float.self)
      for x in 0..<wide {
        // Places that the sensor could not measure are not a number. They count as far away.
        let v = row[x].isFinite ? row[x] : 0
        all[y * wide + x] = v
        far = min(far, v)
        near = max(near, v)
      }
    }
    guard near > far else { return }
    let grey = all.map { UInt8(max(0, min(255, ($0 - far) / (near - far) * 255))) }
    guard let data = CGDataProvider(data: Data(grey) as CFData),
      let image = CGImage(
        width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: wide, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: data, decode: nil, shouldInterpolate: false,
        intent: .defaultIntent)
    else { return }
    let out = NSMutableData()
    guard let to = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return }
    CGImageDestinationAddImage(to, image, nil)
    guard CGImageDestinationFinalize(to) else { return }
    try? Files.save(out as Data, folder.appendingPathComponent(name))
  }
}
