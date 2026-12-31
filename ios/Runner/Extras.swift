import UIKit
import yfcm_native

#if canImport(LockedCameraCapture)
  import LockedCameraCapture
#endif

/// What only the app itself can do for its extensions, because the system looks for it here and not in a framework.
enum Extras {
  private static let handed = Notification.Name("yfcm.handed")
  private static var ready = false
  private static var early: [[String]] = []

  /// Called once, before the engine starts.
  static func start() {
    let center = NotificationCenter.default
    center.addObserver(forName: Notification.Name("yfcm.ready"), object: nil, queue: .main) { _ in
      ready = true
      early.forEach { center.post(name: handed, object: $0) }
      early = []
      collect()
    }
    center.addObserver(forName: Notification.Name("yfcm.glance"), object: nil, queue: .main) { n in
      guard let folder = n.object as? String else { return }
      tellTheLockScreen(URL(fileURLWithPath: folder, isDirectory: true))
    }
    center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
      if ready { collect() }
    }
  }

  /// Gives a link to Dart, with files behind it that belong to it. It waits until Dart is there.
  static func hand(_ words: [String]) {
    DispatchQueue.main.async {
      if ready { NotificationCenter.default.post(name: handed, object: words) } else { early.append(words) }
    }
  }

  // MARK: the camera of the Lock Screen

  /// Its look goes through the system, because that camera may not read anything of the app.
  private static func tellTheLockScreen(_ folder: URL) {
    guard #available(iOS 18.0, *) else { return }
    guard let data = try? Data(contentsOf: folder.appendingPathComponent("glance.json")),
      let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      let now = said["now"] as? [String: Any], let id = now["id"] as? String, let name = now["name"] as? String
    else { return }
    let look = LockedLook(id: id, name: name, cube: (now["cube"] as? String).flatMap { Data(base64Encoded: $0) })
    Task {
      do { try await CaptureIntent.updateAppContext(look) } catch {
        NSLog("yfcm: the lock screen keeps its look: %@", error.localizedDescription)
      }
    }
  }

  /// Takes the photos that were taken on the Lock Screen into the roll.
  private static func collect() {
    #if canImport(LockedCameraCapture)
      guard #available(iOS 18.0, *) else { return }
      Task { @MainActor in
        for session in LockedCameraCaptureManager.shared.sessionContentURLs {
          await take(session)
          try? await LockedCameraCaptureManager.shared.invalidateSessionContent(at: session)
        }
      }
    #endif
  }

  /// Copies all photos of one session and hands them over, those of one camera together.
  @MainActor
  private static func take(_ session: URL) async {
    let files = FileManager.default
    let all = (try? files.contentsOfDirectory(at: session, includingPropertiesForKeys: nil)) ?? []
    let to = files.temporaryDirectory.appendingPathComponent("locked-\(UUID().uuidString)", isDirectory: true)
    try? files.createDirectory(at: to, withIntermediateDirectories: true)
    var byCamera: [String: [String]] = [:]
    for photo in all where ["heic", "jpg", "dng"].contains(photo.pathExtension.lowercased()) {
      let kept = to.appendingPathComponent(photo.lastPathComponent)
      guard (try? files.copyItem(at: photo, to: kept)) != nil else { continue }
      // Its name is the camera, then a number.
      let camera = photo.lastPathComponent.components(separatedBy: "@").first?.removingPercentEncoding ?? ""
      byCamera[camera, default: []].append(kept.path)
    }
    for (camera, photos) in byCamera {
      var link = URLComponents()
      link.scheme = "yfcm"
      link.host = "kept"
      link.queryItems = [URLQueryItem(name: "camera", value: camera)]
      hand([link.string ?? "yfcm://kept"] + photos.sorted())
    }
  }
}
