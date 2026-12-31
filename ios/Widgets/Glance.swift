import ImageIO
import SwiftUI
import UIKit
import WidgetKit

/// What the app wrote for its widgets: `glance.json` and pictures beside it. `lib/around/glance.dart` makes them.
struct Glance {
  struct Photo {
    var id: String
    var file: URL
    var words: String
  }
  struct Camera: Identifiable {
    var id: String
    var name: String
    var file: URL?
  }

  /// False when the app was signed without a shared folder. Then nothing of the app is known here, and the widgets say so.
  var shared = false
  var last: Photo?
  var memories: [String: Photo] = [:]
  var cameras: [Camera] = []
  private var words: [String: String] = [:]

  static func read() -> Glance {
    var g = Glance()
    guard let folder = Shared.house?.appendingPathComponent("glance", isDirectory: true) else { return g }
    g.shared = true
    guard let data = try? Data(contentsOf: folder.appendingPathComponent("glance.json")),
      let said = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { return g }
    func photo(_ any: Any?) -> Photo? {
      guard let j = any as? [String: Any], let id = j["id"] as? String, let name = j["picture"] as? String else { return nil }
      return Photo(id: id, file: folder.appendingPathComponent(name), words: j["words"] as? String ?? "")
    }
    g.words = said["words"] as? [String: String] ?? [:]
    g.last = photo(said["last"])
    for (day, one) in said["memories"] as? [String: Any] ?? [:] { g.memories[day] = photo(one) }
    g.cameras = (said["cameras"] as? [[String: Any]] ?? []).compactMap { j in
      guard let id = j["id"] as? String, let name = j["name"] as? String else { return nil }
      return Camera(id: id, name: name, file: (j["picture"] as? String).map { folder.appendingPathComponent($0) })
    }
    return g
  }

  func say(_ key: String, _ english: String) -> String { words[key] ?? english }

  /// Why there is no photo: none was taken, or this copy of the app may not show any here.
  var nothing: String {
    shared ? say("none", "Your next photo shows up here.") : "This copy of yfcm cannot show photos here. Tap to see them."
  }

  static func day(_ date: Date) -> String {
    let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
    return String(format: "%02d-%02d", c.month ?? 0, c.day ?? 0)
  }

  /// A widget has little memory, so the picture is opened no larger than it is shown.
  static func open(_ file: URL, longest: Int = 900) -> UIImage? {
    guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
    let how: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: longest, kCGImageSourceShouldCacheImmediately: true,
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary).map { UIImage(cgImage: $0) }
  }
}

/// The colours of yfcm, the ones of `YfBrand.yfcm` for dark pages. Widgets are dark in light too, like the camera itself.
enum Lamp {
  static let ground = Color(red: 0.071, green: 0.047, blue: 0.039)
  static let ring = Color(red: 0.251, green: 0.188, blue: 0.165)
  static let ink = Color(red: 0.973, green: 0.933, blue: 0.918)
  static let soft = Color(red: 0.769, green: 0.682, blue: 0.651)
  static let glow = Color(red: 1.0, green: 0.478, blue: 0.361)
}

extension View {
  /// Since iOS 17 the system wants to know what the ground is, because it takes it away in some places.
  @ViewBuilder func ground(_ colour: Color) -> some View {
    if #available(iOS 17.0, *) {
      containerBackground(colour, for: .widget)
    } else {
      frame(maxWidth: .infinity, maxHeight: .infinity).background(colour)
    }
  }
}

extension Image {
  /// Photos keep their colours also where the system paints all widgets in one.
  @ViewBuilder var filled: some View {
    if #available(iOS 18.0, *) {
      resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
    } else {
      resizable().scaledToFill()
    }
  }
}
