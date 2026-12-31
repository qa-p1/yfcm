import AppKit
import FlutterMacOS
import Photos

/// The door between Dart and the Mac. Dart asks over `yfcm/capture` and hears what happens over `yfcm/states`.
public class YfcmNativePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let textures: FlutterTextureRegistry
  private weak var registrar: FlutterPluginRegistrar?
  private var lives: [Int64: LiveTexture] = [:]
  private let camera = CameraSession()
  private let desk: Desk
  private var sink: FlutterEventSink?

  public static func register(with registrar: FlutterPluginRegistrar) {
    Opener.start()
    Films.start()
    let me = YfcmNativePlugin(registrar)
    let door = FlutterMethodChannel(name: "yfcm/capture", binaryMessenger: registrar.messenger)
    registrar.addMethodCallDelegate(me, channel: door)
    FlutterEventChannel(name: "yfcm/states", binaryMessenger: registrar.messenger).setStreamHandler(me)
    Photos.start(registrar.messenger)
    RollDoors.open(registrar.messenger)
    Senses.start(registrar.messenger)
    FlutterMethodChannel(name: "yfcm/around", binaryMessenger: registrar.messenger).setMethodCallHandler { Around.handle($0, $1) }
    LivePair.start(registrar.messenger)
    let desk = me.desk
    FlutterMethodChannel(name: "yfcm/desk", binaryMessenger: registrar.messenger).setMethodCallHandler { desk.handle($0, $1) }
    FlutterEventChannel(name: "yfcm/desk/events", binaryMessenger: registrar.messenger).setStreamHandler(desk)
  }

  private init(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    textures = registrar.textures
    desk = Desk(registrar)
    super.init()
    camera.texture = { [weak self] live in self?.lives.values.first { $0.live == live } }
    camera.say = { [weak self] s in self?.sink?(s) }
    camera.changed = { [weak self] in self?.desk.say(["cameras": true]) }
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
      camera.open(args) { why in
        DispatchQueue.main.async { result(why.map { FlutterError(code: $0, message: nil, details: nil) }) }
      }
    case "set":
      camera.set(args)
      result(nil)
    case "take":
      camera.photo(args["folder"] as? String ?? "") { files, why in
        result(files ?? FlutterError(code: why ?? "failed", message: nil, details: nil))
      }
    case "close": camera.close { DispatchQueue.main.async { result(nil) } }
    case "facts": camera.facts { result($0) }
    case "memory": result(Self.memory())
    case "places":
      let find = { (d: FileManager.SearchPathDirectory) -> String in
        let base = FileManager.default.urls(for: d, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("yfcm", isDirectory: true).path
      }
      result(["data": find(.applicationSupportDirectory), "cache": find(.cachesDirectory), "many": find(.picturesDirectory)])
    case "addToPhotos": Album.add(args["path"] as? String ?? "") { result($0) }
    case "share":
      share(args["paths"] as? [String] ?? [])
      result(nil)
    case "settings":
      if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
        NSWorkspace.shared.open(url)
      }
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func share(_ paths: [String]) {
    guard let view = registrar?.view, !paths.isEmpty else { return }
    let picker = NSSharingServicePicker(items: paths.map { URL(fileURLWithPath: $0) })
    // Below the middle, where the button of the page is.
    let up = view.isFlipped ? view.bounds.maxY - 60 : 60
    picker.show(relativeTo: NSRect(x: view.bounds.midX, y: up, width: 1, height: 1), of: view, preferredEdge: .maxY)
  }

  /// Megabytes that count for the system.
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

/// `yfcm` in a terminal, called by native/macos/cli.c. The answer is as in yfcm_cli.
@_cdecl("yfcm_native_command_line")
public func yfcmNativeCommandLine(_ count: Int32, _ words: UnsafePointer<UnsafePointer<CChar>?>?) -> Int32 {
  guard count > 1, let words else { return -1 }
  Opener.start()
  return yfcm_cli(count, words)
}

/// The photos of the system.
enum Album {
  /// Adds a finished picture. Answers "ok", "refused" or "failed".
  static func add(_ path: String, _ done: @escaping (String) -> Void) {
    let tell = { (s: String) in DispatchQueue.main.async { done(s) } }
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized || status == .limited else { return tell("refused") }
      PHPhotoLibrary.shared().performChanges({
        let url = URL(fileURLWithPath: path)
        if ["mov", "mp4", "m4v"].contains(url.pathExtension.lowercased()) {
          _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        } else {
          _ = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
        }
      }) { ok, _ in tell(ok ? "ok" : "failed") }
    }
  }
}
