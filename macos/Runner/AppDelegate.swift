import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Photos that were opened with yfcm, or dropped onto its icon. native/macos/Classes/Desk.swift listens.
  override func application(_ application: NSApplication, open urls: [URL]) {
    NotificationCenter.default.post(name: Notification.Name("yfcm.opened"), object: urls)
  }
}
