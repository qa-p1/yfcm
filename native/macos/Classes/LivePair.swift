import FlutterMacOS
import Foundation
import ImageIO
import Photos

/// Live photos that yfcm made out of a film. For the system they are a photo and a film with the same mark, and it puts
/// them together.
enum LivePair {
  static func start(_ messenger: FlutterBinaryMessenger) {
    let door = FlutterMethodChannel(name: "yfcm/live", binaryMessenger: messenger)
    door.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      let photo = args["photo"] as? String ?? ""
      switch call.method {
      case "markLive":
        let to = args["to"] as? String ?? "", id = args["id"] as? String ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
          let ok = mark(photo, to: to, id: id)
          DispatchQueue.main.async { result(ok) }
        }
      case "addLive": add(photo, film: args["film"] as? String ?? "") { result($0) }
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Writes the photo once more with the mark that its film has already.
  private static func mark(_ photo: String, to: String, id: String) -> Bool {
    let from = URL(fileURLWithPath: photo) as CFURL
    guard let source = CGImageSourceCreateWithURL(from, nil), let kind = CGImageSourceGetType(source) else { return false }
    guard let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: to) as CFURL, kind, 1, nil) else { return false }
    let more: [String: Any] = [
      kCGImagePropertyMakerAppleDictionary as String: ["17": id],
      kCGImageDestinationLossyCompressionQuality as String: 0.95,
    ]
    CGImageDestinationAddImageFromSource(out, source, 0, more as CFDictionary)
    return CGImageDestinationFinalize(out)
  }

  /// Puts both into the photos of the system as one live photo. Answers "ok", "refused" or "failed".
  private static func add(_ photo: String, film: String, _ done: @escaping (String) -> Void) {
    let tell = { (s: String) in DispatchQueue.main.async { done(s) } }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else { return tell("refused") }
      PHPhotoLibrary.shared().performChanges({
        let both = PHAssetCreationRequest.forAsset()
        both.addResource(with: .photo, fileURL: URL(fileURLWithPath: photo), options: nil)
        both.addResource(with: .pairedVideo, fileURL: URL(fileURLWithPath: film), options: nil)
      }) { ok, _ in tell(ok ? "ok" : "failed") }
    }
  }
}
