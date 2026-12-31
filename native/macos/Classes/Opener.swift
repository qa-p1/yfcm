import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Opens the photos that Rust does not know: HEIF, and with them DNG and the RAW files of real cameras.
enum Opener {
  /// Holds the pixels until Rust has taken them.
  private final class Kept {
    var pixels: UnsafeMutableRawPointer
    var exif: UnsafeMutablePointer<CChar>?
    init(bytes: Int, exif: String?) {
      pixels = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
      self.exif = exif.flatMap { strdup($0) }
    }
    deinit {
      pixels.deallocate()
      free(exif)
    }
  }

  private static let context = CIContext(options: [.cacheIntermediates: false])

  static func start() {
    yfcm_set_opener(
      { path, longest, out in
        guard let path, let out else { return false }
        return autoreleasepool { Opener.open(URL(fileURLWithPath: String(cString: path)), Int(longest), out) }
      },
      { out in
        guard let keep = out?.pointee.keep else { return }
        Unmanaged<Kept>.fromOpaque(keep).release()
      })
  }

  private static func give(_ kept: Kept, _ wide: Int, _ high: Int, _ kind: UInt32, _ line: Int, _ out: UnsafeMutablePointer<YfcmOpened>) {
    out.pointee = YfcmOpened(
      wide: UInt32(wide), high: UInt32(high), kind: kind,
      pixels: UnsafePointer(kept.pixels.assumingMemoryBound(to: UInt8.self)), line: line,
      exif: kept.exif.map { UnsafePointer($0) }, keep: Unmanaged.passRetained(kept).toOpaque())
  }

  private static func open(_ url: URL, _ longest: Int, _ out: UnsafeMutablePointer<YfcmOpened>) -> Bool {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return false }
    let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    let exif = json(all)
    let type = (CGImageSourceGetType(source) as String?).flatMap { UTType($0) }
    if type?.conforms(to: .rawImage) == true { return raw(url, longest, exif, out) }

    let size = max(all[kCGImagePropertyPixelWidth] as? Int ?? 0, all[kCGImagePropertyPixelHeight] as? Int ?? 0)
    let want = longest > 0 ? min(longest, max(size, 1)) : max(size, 1)
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: want, kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return false }
    let line = image.width * 4
    let kept = Kept(bytes: line * image.height, exif: exif)
    guard
      let canvas = CGContext(
        data: kept.pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: line, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return false }
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    give(kept, image.width, image.height, 0, line, out)
    return true
  }

  /// One RAW picture as plain light: no tone curve, no sharpening, no local changes.
  private static func raw(_ url: URL, _ longest: Int, _ exif: String?, _ out: UnsafeMutablePointer<YfcmOpened>) -> Bool {
    guard let f = CIRAWFilter(imageURL: url), let space = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else { return false }
    f.boostAmount = 0
    f.boostShadowAmount = 0
    f.isGamutMappingEnabled = false
    if f.isSharpnessSupported { f.sharpnessAmount = 0 }
    if f.isContrastSupported { f.contrastAmount = 0 }
    if f.isDetailSupported { f.detailAmount = 0 }
    if f.isLocalToneMapSupported { f.localToneMapAmount = 0 }
    if f.isLuminanceNoiseReductionSupported { f.luminanceNoiseReductionAmount = 0.2 }
    if f.isColorNoiseReductionSupported { f.colorNoiseReductionAmount = 0.6 }
    let side = max(f.nativeSize.width, f.nativeSize.height)
    if longest > 0, side > 0 { f.scaleFactor = Float(min(1, CGFloat(longest) / side)) }
    guard let image = f.outputImage else { return false }
    let box = image.extent.integral
    let (wide, high) = (Int(box.width), Int(box.height))
    guard wide > 0, high > 0 else { return false }
    let line = wide * 8
    let kept = Kept(bytes: line * high, exif: exif)
    context.render(image, toBitmap: kept.pixels, rowBytes: line, bounds: box, format: .RGBAh, colorSpace: space)
    context.clearCaches()
    give(kept, wide, high, 1, line, out)
    return true
  }

  private static func json(_ all: [CFString: Any]) -> String? {
    let exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
    let tiff = all[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
    let gps = all[kCGImagePropertyGPSDictionary] as? [CFString: Any] ?? [:]
    // The picture comes upright.
    var out: [String: Any] = ["orientation": 1]
    out["taken"] = exif[kCGImagePropertyExifDateTimeOriginal] ?? tiff[kCGImagePropertyTIFFDateTime]
    out["offset"] = exif[kCGImagePropertyExifOffsetTimeOriginal]
    out["make"] = tiff[kCGImagePropertyTIFFMake]
    out["model"] = tiff[kCGImagePropertyTIFFModel]
    out["lens"] = exif[kCGImagePropertyExifLensModel]
    out["artist"] = tiff[kCGImagePropertyTIFFArtist]
    out["copyright"] = tiff[kCGImagePropertyTIFFCopyright]
    out["shutter"] = exif[kCGImagePropertyExifExposureTime]
    out["aperture"] = exif[kCGImagePropertyExifFNumber]
    out["iso"] = (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first
    out["focal"] = exif[kCGImagePropertyExifFocalLength]
    out["focal35"] = (exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? NSNumber)?.intValue
    if let n = gps[kCGImagePropertyGPSLatitude] as? Double, let e = gps[kCGImagePropertyGPSLongitude] as? Double {
      let south = gps[kCGImagePropertyGPSLatitudeRef] as? String == "S"
      let west = gps[kCGImagePropertyGPSLongitudeRef] as? String == "W"
      out["place"] = [south ? -n : n, west ? -e : e]
      out["height"] = gps[kCGImagePropertyGPSAltitude]
    }
    guard JSONSerialization.isValidJSONObject(out), let data = try? JSONSerialization.data(withJSONObject: out) else { return nil }
    return String(data: data, encoding: .utf8)
  }
}
