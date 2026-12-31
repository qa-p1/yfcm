import SwiftUI

/// yfcm on a watch: the live picture of the iPhone, its shutter, timer, zoom and cameras. The iPhone does the work and keeps the
/// photos.
@main
struct YfcmWatchApp: App {
  @StateObject private var phone = Phone()
  @Environment(\.scenePhase) private var phase

  var body: some Scene {
    WindowGroup { FinderView(phone: phone) }
      .onChange(of: phase) { _, now in
        if now == .active { phone.hello() }
      }
  }
}
