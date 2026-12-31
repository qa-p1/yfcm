import SwiftUI
import WidgetKit

@main
struct YfcmWidgetBundle: WidgetBundle {
  var body: some Widget {
    LastPhotoWidget()
    MemoryWidget()
    CamerasWidget()
    if #available(iOS 17.0, *) { OneCameraWidget() }
    if #available(iOS 18.0, *) { CaptureControl() }
    if #available(iOS 18.0, *) { OneCameraControl() }
  }
}
