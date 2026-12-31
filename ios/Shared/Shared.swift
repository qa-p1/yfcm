import Foundation

/// What the app, its widgets, the controls and the camera of the Lock Screen have in common. Small on purpose, because it is
/// built into each of them.
enum Shared {
  /// The folder that the app and its widgets share. It is only there when the app was signed with such a group.
  /// `docs/device-tests.md` says how. Programs that sign apps for a person give the group another name and write it down.
  static var house: URL? {
    let bundle = Bundle.main
    var id = bundle.bundleIdentifier ?? ""
    // The widgets have the name of the app with a word behind it.
    if bundle.bundleURL.pathExtension == "appex" { id = id.split(separator: ".").dropLast().joined(separator: ".") }
    let named = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
    for group in named + ["group." + id] {
      if let found = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return found }
    }
    return nil
  }

  static func link(_ what: String, _ id: String = "") -> URL {
    let tail = id.isEmpty ? "" : "/" + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)
    return URL(string: "yfcm://" + what + tail) ?? URL(fileURLWithPath: "/")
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
