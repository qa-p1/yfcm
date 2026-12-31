import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// What only the system knows of a picture: who stands in front, how deep it is, and how a HEIF is written.
/// The same file serves iOS and macOS. Nothing here is for the main thread.
enum Pictures {
  static let canHeif = (CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []).contains(UTType.heic.identifier)

  /// Makes a HEIF out of a file that has lost nothing. Its data and colours go along.
  static func heif(from: String, to: String, quality: Double) -> Bool {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: from) as CFURL, nil),
      let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: to) as CFURL, UTType.heic.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImageFromSource(out, source, 0, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    return CGImageDestinationFinalize(out)
  }

  /// Finds people and writes where they are, white on black. False when there is nobody.
  static func person(in path: String, to: String) -> Bool {
    guard let image = upright(path, 1536) else { return false }
    let ask = VNGeneratePersonSegmentationRequest()
    ask.qualityLevel = .accurate
    ask.outputPixelFormat = kCVPixelFormatType_OneComponent8
    do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([ask]) } catch { return false }
    guard let mask = ask.results?.first?.pixelBuffer else { return false }
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(mask) else { return false }
    let (wide, high) = (CVPixelBufferGetWidth(mask), CVPixelBufferGetHeight(mask))
    let line = CVPixelBufferGetBytesPerRow(mask)
    var cells = [UInt8](repeating: 0, count: wide * high)
    var sure = 0
    for y in 0..<high {
      let row = base.advanced(by: y * line).assumingMemoryBound(to: UInt8.self)
      for x in 0..<wide {
        cells[y * wide + x] = row[x]
        if row[x] > 127 { sure += 1 }
      }
    }
    // Less than this is a pattern on a wall that looks like somebody.
    return sure * 250 > wide * high && write(cells, wide, high, to)
  }

  /// Writes the depth that a portrait photo brings along: near is white. False when it has none.
  static func depth(of path: String, to: String) -> Bool {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return false }
    let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let turn = (all?[kCGImagePropertyOrientation] as? NSNumber).flatMap { CGImagePropertyOrientation(rawValue: $0.uint32Value) } ?? .up
    for kind in [kCGImageAuxiliaryDataTypeDisparity, kCGImageAuxiliaryDataTypeDepth] {
      guard let info = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, kind) as? [AnyHashable: Any],
        let read = try? AVDepthData(fromDictionaryRepresentation: info)
      else { continue }
      let map = read.applyingExifOrientation(turn).converting(toDepthDataType: kCVPixelFormatType_DisparityFloat32).depthDataMap
      CVPixelBufferLockBaseAddress(map, .readOnly)
      defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
      guard let base = CVPixelBufferGetBaseAddress(map) else { continue }
      let (wide, high) = (CVPixelBufferGetWidth(map), CVPixelBufferGetHeight(map))
      let line = CVPixelBufferGetBytesPerRow(map)
      var values = [Float](repeating: 0, count: wide * high)
      for y in 0..<high {
        let row = base.advanced(by: y * line).assumingMemoryBound(to: Float.self)
        for x in 0..<wide where row[x].isFinite { values[y * wide + x] = row[x] }
      }
      guard let low = values.min(), let top = values.max(), top - low > 0.01 else { continue }
      return write(values.map { UInt8(($0 - low) / (top - low) * 255) }, wide, high, to)
    }
    return false
  }

  /// The picture upright, `longest` pixels large.
  private static func upright(_ path: String, _ longest: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: longest,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
  }

  private static func write(_ cells: [UInt8], _ wide: Int, _ high: Int, _ to: String) -> Bool {
    guard let data = CGDataProvider(data: Data(cells) as CFData),
      let image = CGImage(
        width: wide, height: high, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: wide, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: data, decode: nil, shouldInterpolate: false,
        intent: .defaultIntent),
      let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: to) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(out, image, nil)
    return CGImageDestinationFinalize(out)
  }

  /// Answers a question of Dart about a picture, away from the main thread. False when it is another kind of question.
  static func answer(_ method: String, _ args: [String: Any], _ done: @escaping (Any?) -> Void) -> Bool {
    func text(_ key: String) -> String { args[key] as? String ?? "" }
    let work: () -> Bool
    switch method {
    case "canHeif": work = { canHeif }
    case "canFindPerson": work = { true }
    case "toHeif":
      let quality = args["quality"] as? Double ?? 0.9
      work = { heif(from: text("from"), to: text("to"), quality: quality) }
    case "findPerson": work = { person(in: text("path"), to: text("to")) }
    case "depthOf": work = { depth(of: text("path"), to: text("to")) }
    default: return false
    }
    DispatchQueue.global(qos: .userInitiated).async {
      let said = autoreleasepool { work() }
      DispatchQueue.main.async { done(said) }
    }
    return true
  }
}
