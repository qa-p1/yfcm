import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    self.minSize = NSSize(width: 340, height: 460)
    self.setContentSize(NSSize(width: 1180, height: 800))
    self.center()
    // Where it stood last time wins over all of this.
    self.setFrameAutosaveName("main")

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
