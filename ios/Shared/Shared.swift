import Foundation

/// What the app, its widgets, the controls and the camera of the Lock Screen have in common. Small on purpose, because it is
/// built into each of them.
enum Shared {
  /// Only there when the app was signed with this group. `docs/device-tests.md` says how.
  static let group = "group.io.github.qap1.yfcm"

  static func link(_ what: String, _ id: String? = nil) -> URL {
    var text = "yfcm://\(what)"
    if let id { text += "/" + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id) }
    return URL(string: text) ?? URL(fileURLWithPath: "/")
  }
}

/// The look of the camera in use, small enough for the four kilobytes that the system carries to the Lock Screen: its colours
/// as a cube with nine steps, three bytes for each corner. The photo itself is developed by the app, with everything.
struct LockedLook: Codable, Sendable {
  var id: String
  var name: String
  var cube: Data?
  static let steps = 9
}
