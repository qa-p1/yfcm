import AVFoundation
import AVKit
import Flutter
import Photos
import UIKit

/// The door between Dart and the camera. Dart asks over `yfcm/capture` and hears what happens over `yfcm/states`.
public class YfcmNativePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let textures: FlutterTextureRegistry
  private weak var registrar: FlutterPluginRegistrar?
  private var lives: [Int64: LiveTexture] = [:]
  private let camera = CameraSession()
  private var sink: FlutterEventSink?
  private var buttons: Any?
  /// The buttons belong to the shutter while the camera page is in front.
  private var keys = true

  public static func register(with registrar: FlutterPluginRegistrar) {
    Opener.start()
    Films.start()
    Photos.start(registrar)
    Around.start(registrar)
    Wrist.start(registrar)
    Senses.start(registrar.messenger())
    LivePair.start(registrar.messenger())
    let me = YfcmNativePlugin(registrar)
    let door = FlutterMethodChannel(name: "yfcm/capture", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(me, channel: door)
    PaperDoor.open(registrar.messenger())
    RollDoors.open(registrar.messenger())
    FlutterEventChannel(name: "yfcm/states", binaryMessenger: registrar.messenger()).setStreamHandler(me)
    FlutterEventChannel(name: "yfcm/tilt", binaryMessenger: registrar.messenger()).setStreamHandler(Tilt())
    FlutterEventChannel(name: "yfcm/shake", binaryMessenger: registrar.messenger()).setStreamHandler(Shake())
    FlutterEventChannel(name: "yfcm/steady", binaryMessenger: registrar.messenger()).setStreamHandler(Sway())
  }

  private init(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    textures = registrar.textures()
    super.init()
    camera.texture = { [weak self] live in self?.lives.values.first { $0.live == live } }
    camera.say = { [weak self] s in self?.sink?(s) }
  }

  public func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }
  public func onCancel(withArguments _: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "texture":
      let t = LiveTexture(live: UInt32(call.arguments as? Int ?? 0), registry: textures)
      lives[t.id] = t
      result(t.id)
    case "textureEnd":
      lives.removeValue(forKey: Int64(call.arguments as? Int ?? -1))?.end()
      result(nil)
    case "lenses": result(camera.lenses())
    case "open":
      catchButtons()
      camera.open(args) { why in
        DispatchQueue.main.async { result(why.map { FlutterError(code: $0, message: nil, details: nil) }) }
      }
    case "set":
      camera.set(args)
      result(nil)
    case "take":
      camera.photo(args["folder"] as? String ?? "", raw: args["raw"] as? Bool ?? false) { files, why in
        result(files ?? FlutterError(code: why ?? "failed", message: nil, details: nil))
      }
    case "row":
      camera.row(args["folder"] as? String ?? "", args["steps"] as? [[String: Any]] ?? []) { all, why in
        result(all ?? FlutterError(code: why ?? "failed", message: nil, details: nil))
      }
    case "grey": camera.grey(call.arguments as? [Double] ?? []) { result($0) }
    case "keys":
      keys = call.arguments as? Bool ?? true
      if #available(iOS 17.2, *) { (buttons as? AVCaptureEventInteraction)?.isEnabled = keys }
      result(nil)
    case "offer":
      camera.offer(args["names"] as? [String] ?? [], now: args["now"] as? Int ?? 0)
      result(nil)
    case "close": camera.close { DispatchQueue.main.async { result(nil) } }
    case "facts": camera.facts { result($0) }
    case "memory": result(Self.memory())
    case "places":
      let find = { (d: FileManager.SearchPathDirectory) in
        FileManager.default.urls(for: d, in: .userDomainMask).first?.path ?? NSTemporaryDirectory()
      }
      // Documents, so that the originals can be seen in the Files app and are part of a backup.
      result(["data": find(.documentDirectory), "cache": find(.cachesDirectory)])
    case "addToPhotos": Album.add(args["path"] as? String ?? "") { result($0) }
    case "share": share(args["paths"] as? [String] ?? []) { result(nil) }
    case "settings":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  /// Volume buttons and the camera button of new iPhones press the shutter.
  private func catchButtons() {
    guard buttons == nil, #available(iOS 17.2, *), let view = registrar?.viewController?.view ?? Self.window()?.rootViewController?.view
    else { return }
    let press = AVCaptureEventInteraction { [weak self] event in
      switch event.phase {
      case .began: self?.sink?(["button": "down"])
      case .ended: self?.sink?(["button": "up"])
      default: self?.sink?(["button": "cancel"])
      }
    }
    press.isEnabled = keys
    view.addInteraction(press)
    buttons = press
  }

  private func share(_ paths: [String], _ done: @escaping () -> Void) {
    guard var top = Self.window()?.rootViewController else { return done() }
    while let next = top.presentedViewController { top = next }
    let sheet = UIActivityViewController(activityItems: paths.map { URL(fileURLWithPath: $0) }, applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 60, width: 1, height: 1)
    top.present(sheet, animated: true, completion: done)
  }

  private static func window() -> UIWindow? {
    UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
  }

  /// Megabytes that count against the limit of the system.
  private static func memory() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let ok = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
  }
}

/// The photos of the system.
enum Album {
  /// Adds a finished picture. Answers "ok", "refused" or "failed".
  static func add(_ path: String, _ done: @escaping (String) -> Void) {
    let tell = { (s: String) in DispatchQueue.main.async { done(s) } }
    let level: PHAccessLevel = PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized ? .readWrite : .addOnly
    PHPhotoLibrary.requestAuthorization(for: level) { status in
      guard status == .authorized || status == .limited else { return tell("refused") }
      PHPhotoLibrary.shared().performChanges({
        let url = URL(fileURLWithPath: path)
        let asset = ["mov", "mp4", "m4v"].contains(url.pathExtension.lowercased())
          ? PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
          : PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
        // Its own album needs the right to read. Without it the photo stands among all photos.
        guard level == .readWrite, let made = asset?.placeholderForCreatedAsset else { return }
        let all = PHFetchOptions()
        all.predicate = NSPredicate(format: "title = %@", "yfcm")
        let found = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: all).firstObject
        let album = found.flatMap { PHAssetCollectionChangeRequest(for: $0) }
          ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: "yfcm")
        album.addAssets([made] as NSArray)
      }) { ok, _ in tell(ok ? "ok" : "failed") }
    }
  }
}
