import AppKit
import FlutterMacOS

/// What belongs to a desktop and not to a camera: files that are dropped or opened, the whole screen, folders that yfcm may
/// see again. Dart asks over `yfcm/desk` and hears over `yfcm/desk/events`.
final class Desk: NSObject, FlutterStreamHandler {
  /// The app posts this with the files that the system gave it. The object is a list of URL.
  static let opened = Notification.Name("yfcm.opened")

  private weak var registrar: FlutterPluginRegistrar?
  private var sink: FlutterEventSink?
  private var before: [String] = []
  private var drop: DropView?
  /// Folders that yfcm was let into. They stay open until it ends.
  private var entered: [URL] = []

  init(_ registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    super.init()
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(open(_:)), name: Desk.opened, object: nil)
    center.addObserver(self, selector: #selector(grew(_:)), name: NSWindow.didEnterFullScreenNotification, object: nil)
    center.addObserver(self, selector: #selector(shrank(_:)), name: NSWindow.didExitFullScreenNotification, object: nil)
  }

  func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    catchDrops()
    return nil
  }
  func onCancel(withArguments _: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func say(_ what: [String: Any]) { sink?(what) }

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "waiting":
      result(before)
      before = []
    case "full":
      registrar?.view?.window?.toggleFullScreen(nil)
      result(nil)
    // An app of the sandbox may not start the tool of the system that cuts out a part of the screen.
    case "canRegion": result(false)
    case "region": result(nil)
    case "remember": result(remember(call.arguments as? String ?? ""))
    case "enter": result(enter(call.arguments as? String ?? ""))
    case "show":
      NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: call.arguments as? String ?? "/")])
      result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  // MARK: files

  private func catchDrops() {
    guard drop == nil, let view = registrar?.view else { return }
    let over = DropView(frame: view.bounds)
    over.autoresizingMask = [.width, .height]
    over.over = { [weak self] on in self?.say(["drag": on]) }
    over.dropped = { [weak self] paths in self?.say(["files": paths]) }
    view.addSubview(over)
    drop = over
  }

  @objc private func open(_ n: Notification) {
    // Files, and links like yfcm://camera/ruby.
    let paths = (n.object as? [URL] ?? []).compactMap { url in
      url.isFileURL ? url.path : url.scheme?.lowercased() == "yfcm" ? url.absoluteString : nil
    }
    if paths.isEmpty { return }
    if let sink { sink(["files": paths]) } else { before += paths }
  }

  // MARK: folders after the next start

  private func remember(_ folder: String) -> String? {
    let url = URL(fileURLWithPath: folder, isDirectory: true)
    let mark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    return mark?.base64EncodedString()
  }

  private func enter(_ mark: String) -> Bool {
    var old = false
    guard let data = Data(base64Encoded: mark),
      let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &old),
      url.startAccessingSecurityScopedResource()
    else { return false }
    entered.append(url)
    return true
  }

  // MARK: window

  @objc private func grew(_: Notification) { say(["full": true]) }
  @objc private func shrank(_: Notification) { say(["full": false]) }
}

/// Lies over the page, sees nothing but files that are dragged, and hands the mouse on to the page below.
private final class DropView: NSView {
  var over: ((Bool) -> Void)?
  var dropped: (([String]) -> Void)?

  private let wanted: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]

  override init(frame: NSRect) {
    super.init(frame: frame)
    registerForDraggedTypes([.fileURL])
  }
  required init?(coder _: NSCoder) { return nil }

  override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

  override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation {
    guard info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: wanted) else { return [] }
    over?(true)
    return .copy
  }
  override func draggingUpdated(_: NSDraggingInfo) -> NSDragOperation { .copy }
  override func draggingExited(_: NSDraggingInfo?) { over?(false) }
  override func draggingEnded(_: NSDraggingInfo) { over?(false) }
  override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
    let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: wanted) as? [URL] ?? []
    if urls.isEmpty { return false }
    dropped?(urls.map(\.path))
    return true
  }
}
