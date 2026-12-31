import CoreImage
import Foundation
import ImageIO

/// A HEIF with 10 bits for each colour. The camera itself writes 8, so it is made of the RAW, which has 12 or more.
enum DeepPhoto {
  /// The path of the photo, or nil when it did not work. Then the RAW is kept as it came.
  static func write(_ raw: Data, _ folder: URL) -> String? {
    autoreleasepool {
      guard let f = CIRAWFilter(imageData: raw, identifierHint: nil), let space = CGColorSpace(name: CGColorSpace.displayP3) else {
        return nil
      }
      guard let picture = f.outputImage, !picture.extent.isInfinite, !picture.extent.isEmpty else { return nil }
      // The picture comes upright, so what the file says of its turn must go.
      var said = f.properties
      said[kCGImagePropertyOrientation as String] = 1
      if var tiff = said[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        said[kCGImagePropertyTIFFDictionary as String] = tiff
      }
      let to = folder.appendingPathComponent("original.heic")
      let part = to.appendingPathExtension("part")
      let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
      do {
        try CIContext(options: [.cacheIntermediates: false]).writeHEIF10Representation(
          of: picture.settingProperties(said), to: part, colorSpace: space, options: [quality: 0.95])
        let file = try FileHandle(forWritingTo: part)
        try file.synchronize()
        try file.close()
        try FileManager.default.moveItem(at: part, to: to)
        return to.path
      } catch {
        try? FileManager.default.removeItem(at: part)
        return nil
      }
    }
  }
}
