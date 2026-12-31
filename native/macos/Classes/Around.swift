import AVFoundation
import AppKit
import FlutterMacOS
import Photos

/// What a Mac offers around the app: the menu of the icon in the Dock, what yfcm may use, and pages of the system. Dart asks
/// over `yfcm/around`. A link comes to Dart like a file, through `Desk.swift`.
enum Around {
  /// The entries for the Dock are new: a list of pairs, a title and a link. The app draws them, because only it is asked.
  static let menu = Notification.Name("yfcm.menu")

  static func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "allowed": result(allowed())
    case "openAllowed":
      let part = ["microphone": "Privacy_Microphone", "photos": "Privacy_Photos", "place": "Privacy_LocationServices"]
      let name = part[call.arguments as? String ?? ""] ?? "Privacy_Camera"
      if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(name)") { NSWorkspace.shared.open(url) }
      result(nil)
    case "open":
      guard let text = call.arguments as? String, let url = URL(string: text), url.scheme == "https",
        NSWorkspace.shared.open(url)
      else { return result(FlutterError(code: "open", message: nil, details: nil)) }
      result(nil)
    case "menu":
      NotificationCenter.default.post(name: menu, object: call.arguments as? [[String]] ?? [])
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private static func allowed() -> [String: String] {
    func said(_ s: AVAuthorizationStatus) -> String {
      switch s {
      case .authorized: return "yes"
      case .notDetermined: return "later"
      default: return "no"
      }
    }
    var out = ["camera": said(AVCaptureDevice.authorizationStatus(for: .video))]
    // An app that never asks for it has no such line.
    if Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil {
      out["microphone"] = said(AVCaptureDevice.authorizationStatus(for: .audio))
    }
    switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
    case .authorized, .limited: out["photos"] = "yes"
    case .notDetermined: out["photos"] = "later"
    default: out["photos"] = "no"
    }
    return out
  }
}
