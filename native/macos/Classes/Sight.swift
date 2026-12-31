import Foundation
import Vision

#if os(iOS)
  import Flutter
  import UIKit
#else
  import FlutterMacOS
  import IOKit.ps
#endif

/// What the device itself can say about a photo: how many faces are on it, and what else. Nothing leaves the device.
final class Sight: NSObject {
  private let work = DispatchQueue(label: "yfcm.sight", qos: .utility)

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "can": result(["faces": true, "words": true])
    case "charging": result(Self.charging())
    case "look":
      let path = (call.arguments as? [String: Any])?["path"] as? String ?? ""
      work.async { RollDoors.say(result, autoreleasepool { Self.look(path) }) }
    default: result(FlutterMethodNotImplemented)
    }
  }

  private static func look(_ path: String) -> [String: Any] {
    let faces = VNDetectFaceRectanglesRequest(), names = VNClassifyImageRequest()
    let photo = VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:])
    var said: [String: Any] = ["words": [String]()]
    // Each for itself, because an older device may do one and not the other.
    if (try? photo.perform([faces])) != nil { said["faces"] = faces.results?.count ?? 0 }
    if (try? photo.perform([names])) != nil {
      // Only words that are right nine times out of ten.
      let sure = (names.results ?? []).filter { $0.hasMinimumRecall(0.01, forPrecision: 0.9) }
      said["words"] = sure.sorted { $0.confidence > $1.confidence }.prefix(12)
        .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
    }
    return said
  }

  private static func charging() -> Bool {
    #if os(iOS)
      UIDevice.current.isBatteryMonitoringEnabled = true
      let now = UIDevice.current.batteryState
      return now == .charging || now == .full
    #else
      guard let all = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return true }
      return IOPSGetProvidingPowerSourceType(all)?.takeUnretainedValue() as String? == "AC Power"
    #endif
  }
}
