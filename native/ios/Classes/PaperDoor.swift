import Flutter
import UIKit

/// Photos on real paper, and a device that stands somewhere alone as a booth. Dart asks over `yfcm/paper`.
final class PaperDoor: NSObject {
  private static let shared = PaperDoor()

  /// The sheet of paper that the PDF was made for, in points.
  private var size = CGSize.zero

  static func open(_ messenger: FlutterBinaryMessenger) {
    let door = FlutterMethodChannel(name: "yfcm/paper", binaryMessenger: messenger)
    door.setMethodCallHandler { call, result in shared.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "print": printPages(args, result)
    case "awake":
      UIApplication.shared.isIdleTimerDisabled = args["on"] as? Bool ?? false
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func printPages(_ args: [String: Any], _ result: @escaping FlutterResult) {
    guard let path = args["path"] as? String, let wide = args["wide"] as? Double, let high = args["high"] as? Double
    else { return result(FlutterError(code: "print", message: "no paper", details: nil)) }
    let url = URL(fileURLWithPath: path)
    guard UIPrintInteractionController.canPrint(url) else {
      return result(FlutterError(code: "print", message: "this file cannot be printed", details: nil))
    }
    size = CGSize(width: wide / 25.4 * 72, height: high / 25.4 * 72)
    let info = UIPrintInfo(dictionary: nil)
    // Photo printers take small paper to its edge, and large paper is mostly plain.
    info.outputType = min(wide, high) < 140 ? .photo : .general
    info.orientation = wide > high ? .landscape : .portrait
    info.jobName = args["title"] as? String ?? "yfcm"
    let page = UIPrintInteractionController.shared
    page.printInfo = info
    page.printingItem = url
    page.delegate = self
    // Called once, also when the person closed the page without printing.
    let ended: UIPrintInteractionController.CompletionHandler = { _, _, error in
      result(error.map { FlutterError(code: "print", message: $0.localizedDescription, details: nil) })
    }
    let open: Bool
    if UIDevice.current.userInterfaceIdiom == .pad, let view = Self.top()?.view {
      let from = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 60, width: 1, height: 1)
      open = page.present(from: from, in: view, animated: true, completionHandler: ended)
    } else {
      open = page.present(animated: true, completionHandler: ended)
    }
    // Then nothing is shown, and nobody would answer.
    if !open { result(FlutterError(code: "print", message: "the page did not open", details: nil)) }
  }

  private static func top() -> UIViewController? {
    let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    var top = window?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }
}

extension PaperDoor: UIPrintInteractionControllerDelegate {
  func printInteractionController(
    _ printInteractionController: UIPrintInteractionController, choosePaper paperList: [UIPrintPaper]
  ) -> UIPrintPaper {
    UIPrintPaper.bestPaper(forPageSize: size, withPapersFrom: paperList)
  }
}
