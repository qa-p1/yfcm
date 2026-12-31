import Foundation

#if os(iOS)
  import Flutter
  import UIKit
#else
  import AppKit
  import FlutterMacOS
#endif

/// The other yf apps: a film for yfvp, a place for yfgo, a photo as a note for yfme. Only those that are here.
final class Friends: NSObject {
  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "there": result(Self.there())
    case "give":
      Self.give(args["to"] as? String ?? "", args["path"] as? String, args["north"] as? Double, args["east"] as? Double) {
        RollDoors.say(result, $0)
      }
    default: result(FlutterMethodNotImplemented)
    }
  }

  private static func place(_ north: Double?, _ east: Double?) -> URL? {
    guard let north, let east else { return nil }
    return URL(string: "geo:\(north),\(east)")
  }

  #if os(iOS)
    /// An iPhone hands files to another app only through the sheet of the system, where yfvp and yfme stand by themselves.
    /// A place is a link, and that works from here.
    private static func there() -> [String] {
      guard let yfgo = URL(string: "yfgo://"), UIApplication.shared.canOpenURL(yfgo) else { return [] }
      return ["yfgo"]
    }

    private static func give(_ to: String, _: String?, _ north: Double?, _ east: Double?, _ done: @escaping (Bool) -> Void) {
      guard to == "yfgo", let link = place(north, east) else { return done(false) }
      UIApplication.shared.open(link, options: [:], completionHandler: done)
    }
  #else
    private static func app(_ name: String) -> URL? {
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: "io.github.qap1.\(name)")
    }

    private static func there() -> [String] { ["yfvp", "yfgo", "yfme"].filter { app($0) != nil } }

    private static func give(_ to: String, _ path: String?, _ north: Double?, _ east: Double?, _ done: @escaping (Bool) -> Void) {
      let what = to == "yfgo" ? place(north, east) : path.map { URL(fileURLWithPath: $0) }
      guard let who = app(to), let what else { return done(false) }
      NSWorkspace.shared.open([what], withApplicationAt: who, configuration: NSWorkspace.OpenConfiguration()) { _, error in
        done(error == nil)
      }
    }
  #endif
}
