import Flutter
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// What comes in from outside: photos of the library, the clipboard, and files and links that another app hands over.
/// Everything is copied into the cache first, and the photos themselves stay as they are. The library needs no permission
/// this way, because the person picks in a window of the system and yfcm sees only what was picked.
final class Photos: NSObject, FlutterStreamHandler, FlutterSceneLifeCycleDelegate {
  private static var one: Photos?

  private var waiting: FlutterResult?
  private var sink: FlutterEventSink?
  /// Handed over before Dart was listening.
  private var early: [String] = []

  static func start(_ registrar: FlutterPluginRegistrar) {
    let me = Photos()
    // Scenes keep no strong hold on who listens.
    one = me
    FlutterMethodChannel(name: "yfcm/photos", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak me] call, result in me?.handle(call, result) }
    FlutterEventChannel(name: "yfcm/handed", binaryMessenger: registrar.messenger()).setStreamHandler(me)
    registrar.addSceneDelegate(me)
  }

  /// Links from widgets, shortcuts and the icon go the same way as those of other apps.
  static func hand(_ got: [String]) { one?.tell(got) }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "pickPhotos": pick(args["most"] as? Int ?? 0, args["kind"] as? String ?? "photos", result)
    case "pastePhoto":
      let photo = UIPasteboard.general.itemProviders.first { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }
      guard let photo else { return result(nil) }
      Self.take([photo]) { result($0.first) }
    default:
      if !Pictures.answer(call.method, args, { result($0) }) { result(FlutterMethodNotImplemented) }
    }
  }

  // ---- the library ----

  /// `kind` is `photos`, `films` or `any`.
  private func pick(_ most: Int, _ kind: String, _ result: @escaping FlutterResult) {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard waiting == nil, var top = scenes.compactMap({ $0.keyWindow }).first?.rootViewController else { return result([String]()) }
    while let next = top.presentedViewController { top = next }
    var wish = PHPickerConfiguration()
    switch kind {
    case "films": wish.filter = .videos
    case "any": wish.filter = .any(of: [.images, .videos])
    default: wish.filter = .images
    }
    // 0 is as many as one likes.
    wish.selectionLimit = most
    wish.selection = .ordered
    // As it lies there, so that a RAW file stays one and a portrait keeps its depth.
    wish.preferredAssetRepresentationMode = .current
    let picker = PHPickerViewController(configuration: wish)
    picker.delegate = self
    picker.presentationController?.delegate = self
    waiting = result
    top.present(picker, animated: true)
  }

  private func picked(_ providers: [NSItemProvider]) {
    guard let done = waiting else { return }
    waiting = nil
    Self.take(providers) { done($0) }
  }

  /// Filled from several threads, each at its own place, behind a lock.
  private final class Found {
    var all: [String?]
    init(_ count: Int) { all = [String?](repeating: nil, count: count) }
  }

  /// Copies what the providers have, in their order. What cannot be read is left out.
  private static func take(_ providers: [NSItemProvider], _ done: @escaping ([String]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    let found = Found(providers.count)
    for (i, provider) in providers.enumerated() {
      let kinds = provider.registeredTypeIdentifiers.filter { UTType($0)?.conforms(to: .image) == true }
      let films = provider.registeredTypeIdentifiers.filter { UTType($0)?.conforms(to: .movie) == true }
      let best = kinds.first(where: { UTType($0)?.conforms(to: .rawImage) == true }) ?? kinds.first ?? films.first
      guard let kind = best else { continue }
      group.enter()
      _ = provider.loadFileRepresentation(forTypeIdentifier: kind) { url, _ in
        // The file is gone as soon as this block ends.
        let kept = url.flatMap { keep($0, named: provider.suggestedName) }
        lock.lock()
        found.all[i] = kept
        lock.unlock()
        group.leave()
      }
    }
    group.notify(queue: .main) { done(found.all.compactMap { $0 }) }
  }

  /// A copy in the cache, in a folder of its own, so that two photos with one name both stay.
  private static func keep(_ url: URL, named: String? = nil) -> String? {
    let files = FileManager.default
    guard let cache = files.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
    let folder = cache.appendingPathComponent("in", isDirectory: true).appendingPathComponent(UUID().uuidString, isDirectory: true)
    let ending = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
    let name = (named ?? url.deletingPathExtension().lastPathComponent).replacingOccurrences(of: "/", with: " ")
    let to = folder.appendingPathComponent(name.hasSuffix(".\(ending)") ? name : "\(name).\(ending)")
    do {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      try files.copyItem(at: url, to: to)
      return to.path
    } catch {
      return nil
    }
  }

  // ---- open in, and links ----

  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions?) -> Bool {
    handed(connectionOptions?.urlContexts ?? [])
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    handed(URLContexts)
  }

  private func handed(_ all: Set<UIOpenURLContext>) -> Bool {
    let urls = all.map { $0.url }
    if urls.isEmpty { return false }
    DispatchQueue.global(qos: .userInitiated).async {
      let got = urls.compactMap { url -> String? in
        if !url.isFileURL { return url.scheme == "yfcm" ? url.absoluteString : nil }
        let open = url.startAccessingSecurityScopedResource()
        defer { if open { url.stopAccessingSecurityScopedResource() } }
        return Self.keep(url)
      }
      DispatchQueue.main.async { self.tell(got) }
    }
    return true
  }

  private func tell(_ got: [String]) {
    if got.isEmpty { return }
    if let sink { sink(got) } else { early += got }
  }

  func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    if !early.isEmpty {
      events(early)
      early = []
    }
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}

extension Photos: PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
  func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
    picker.dismiss(animated: true)
    picked(results.map { $0.itemProvider })
  }

  /// Pulled down instead of closed.
  func presentationControllerDidDismiss(_: UIPresentationController) { picked([]) }
}
