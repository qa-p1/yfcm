import AVFoundation
import CoreLocation
import Flutter
import Photos
import UIKit
import WidgetKit

/// What an iPhone offers around the app: the long press on the icon, widgets, shortcuts, and what yfcm may use.
/// Dart asks over `yfcm/around`. Everything that a person starts outside comes to Dart as a link, over `yfcm/handed`.
final class Around: NSObject, FlutterSceneLifeCycleDelegate {
  /// The app posts this with a link, or with a link and paths of files behind it, as a list of texts.
  static let handed = Notification.Name("yfcm.handed")
  /// The folder with what widgets show is new. The object is its path.
  static let glance = Notification.Name("yfcm.glance")

  /// The folder that the app and its widgets share. It is only there when the app was signed with such a group. Programs that
  /// sign apps for a person give the group another name and write it down. `Shared.swift` looks for it in the same way.
  private static var house: URL? {
    let named = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
    for group in named + ["group." + (Bundle.main.bundleIdentifier ?? "")] {
      if let found = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return found }
    }
    return nil
  }

  private static var one: Around?

  static func start(_ registrar: FlutterPluginRegistrar) {
    let me = Around()
    // Scenes keep no strong hold on who listens.
    one = me
    FlutterMethodChannel(name: "yfcm/around", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak me] call, result in me?.handle(call, result) }
    registrar.addSceneDelegate(me)
    NotificationCenter.default.addObserver(forName: handed, object: nil, queue: .main) { n in
      Photos.hand(n.object as? [String] ?? [])
    }
    // The other half of the app may have been quicker than the engine. It writes here what nobody heard.
    NotificationCenter.default.post(name: Notification.Name("yfcm.ready"), object: nil)
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "allowed": result(Self.allowed())
    case "openAllowed":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    case "open":
      guard let text = call.arguments as? String, let url = URL(string: text) else {
        return result(FlutterError(code: "open", message: nil, details: nil))
      }
      UIApplication.shared.open(url, options: [:]) { ok in
        result(ok ? nil : FlutterError(code: "open", message: nil, details: nil))
      }
    case "glance":
      show(call.arguments as? String ?? "") { result(nil) }
    default: result(FlutterMethodNotImplemented)
    }
  }

  // MARK: what yfcm may use

  private static func allowed() -> [String: String] {
    func said(_ s: AVAuthorizationStatus) -> String {
      switch s {
      case .authorized: return "yes"
      case .notDetermined: return "later"
      default: return "no"
      }
    }
    var out = ["camera": said(AVCaptureDevice.authorizationStatus(for: .video))]
    out["microphone"] = said(AVCaptureDevice.authorizationStatus(for: .audio))
    switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
    case .authorized: out["photos"] = "yes"
    case .limited: out["photos"] = "some"
    default:
      // Adding photos is a smaller right of its own.
      switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
      case .authorized, .limited: out["photos"] = "some"
      case .notDetermined: out["photos"] = "later"
      default: out["photos"] = "no"
      }
    }
    if Bundle.main.object(forInfoDictionaryKey: "NSLocationWhenInUseUsageDescription") != nil {
      switch CLLocationManager().authorizationStatus {
      case .authorizedAlways, .authorizedWhenInUse: out["place"] = "yes"
      case .notDetermined: out["place"] = "later"
      default: out["place"] = "no"
      }
    }
    return out
  }

  // MARK: icon and widgets

  /// Takes the folder that Dart wrote: favourites go behind the icon, and all of it to the widgets.
  private func show(_ folder: String, _ done: @escaping () -> Void) {
    let from = URL(fileURLWithPath: folder, isDirectory: true)
    let said = (try? Data(contentsOf: from.appendingPathComponent("glance.json")))
      .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    let cameras = said["cameras"] as? [[String: Any]] ?? []
    UIApplication.shared.shortcutItems = cameras.prefix(4).compactMap { c in
      guard let id = c["id"] as? String, let name = c["name"] as? String else { return nil }
      return UIApplicationShortcutItem(
        type: Self.link("camera", id), localizedTitle: name, localizedSubtitle: nil,
        icon: UIApplicationShortcutIcon(systemImageName: "camera"), userInfo: nil)
    }
    NotificationCenter.default.post(name: Self.glance, object: folder)
    DispatchQueue.global(qos: .utility).async {
      Self.copy(from)
      DispatchQueue.main.async {
        WidgetCenter.shared.reloadAllTimelines()
        done()
      }
    }
  }

  static func link(_ what: String, _ id: String) -> String {
    "yfcm://\(what)/\(id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)"
  }

  /// Puts a whole new folder beside the old one and changes the two, so that a widget never sees half of it.
  private static func copy(_ from: URL) {
    let files = FileManager.default
    guard let house else { return }
    let to = house.appendingPathComponent("glance", isDirectory: true)
    let new = house.appendingPathComponent("glance.new", isDirectory: true)
    do {
      if files.fileExists(atPath: new.path) { try files.removeItem(at: new) }
      try files.copyItem(at: from, to: new)
      if files.fileExists(atPath: to.path) {
        _ = try files.replaceItemAt(to, withItemAt: new)
      } else {
        try files.moveItem(at: new, to: to)
      }
    } catch {
      NSLog("yfcm: the widgets keep what they had: %@", error.localizedDescription)
    }
  }

  // MARK: the long press on the icon

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    if let item = connectionOptions?.shortcutItem { Photos.hand([item.type]) }
    // Others look at the same options for files and links.
    return false
  }

  func windowScene(
    _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) -> Bool {
    guard shortcutItem.type.hasPrefix("yfcm:") else { return false }
    Photos.hand([shortcutItem.type])
    completionHandler(true)
    return true
  }
}

/// For the shortcuts of the app, which live outside of this framework.
public enum YfcmTool {
  /// Puts the look of a camera on a photo, with everything that belongs to it, and writes a JPEG. The graphics card works only
  /// for apps that are on the screen, so yfcm must be in front.
  public static func develop(_ photo: URL, camera: String, to out: URL) -> Bool {
    Opener.start()
    let words: [NSString] = [
      "yfcm", "develop", photo.path as NSString, "--camera", camera as NSString, "--out", out.path as NSString,
    ]
    var said: [UnsafePointer<CChar>?] = []
    for word in words { said.append(word.utf8String) }
    // Their letters live as long as the words do.
    let answer: Int32 = withExtendedLifetime(words) { yfcm_cli(Int32(said.count), said) }
    return answer == 0
  }
}
