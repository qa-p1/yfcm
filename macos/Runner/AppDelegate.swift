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

  // MARK: the menu of the icon in the Dock

  private var entries: [[String]] = []

  override func applicationWillFinishLaunching(_ notification: Notification) {
    super.applicationWillFinishLaunching(notification)
    NotificationCenter.default.addObserver(forName: Notification.Name("yfcm.menu"), object: nil, queue: .main) { [weak self] n in
      self?.entries = n.object as? [[String]] ?? []
    }
  }

  /// Favourites and a few pages. Dart says which, and each one is a link.
  override func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
    let menu = NSMenu()
    for entry in entries where entry.count == 2 {
      let item = NSMenuItem(title: entry[0], action: #selector(follow(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = entry[1]
      menu.addItem(item)
    }
    return menu
  }

  @objc private func follow(_ item: NSMenuItem) {
    guard let link = item.representedObject as? String, let url = URL(string: link) else { return }
    NSApp.activate(ignoringOtherApps: true)
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    NotificationCenter.default.post(name: Notification.Name("yfcm.opened"), object: [url])
  }

  /// Photos and links that were opened with yfcm, or dropped onto its icon. native/macos/Classes/Desk.swift listens.
  override func application(_ application: NSApplication, open urls: [URL]) {
    NotificationCenter.default.post(name: Notification.Name("yfcm.opened"), object: urls)
  }
}
