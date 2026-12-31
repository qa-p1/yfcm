import AppKit
import FlutterMacOS
import Foundation

/// A photo from the clipboard, and what the system knows of pictures. Files come through the open panel and the window.
enum Photos {
  static func start(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "yfcm/photos", binaryMessenger: messenger).setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      if call.method == "pastePhoto" { return result(paste(args["folder"] as? String ?? NSTemporaryDirectory())) }
      if !Pictures.answer(call.method, args, { result($0) }) { result(FlutterMethodNotImplemented) }
    }
  }

  private static func paste(_ folder: String) -> String? {
    let board = NSPasteboard.general
    // A file that was copied in the Finder comes with all of its data.
    let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
    if let file = files?.first { return file.path }
    guard let raw = board.data(forType: .png) ?? board.data(forType: .tiff), let image = NSBitmapImageRep(data: raw),
      let png = image.representation(using: .png, properties: [:])
    else { return nil }
    let to = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("\(UUID().uuidString).png")
    do {
      try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
      try png.write(to: to)
      return to.path
    } catch {
      return nil
    }
  }
}
