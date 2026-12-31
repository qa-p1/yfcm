import AppIntents
import SwiftUI
import WidgetKit

// Widgets that open a camera, and the two buttons for Control Center, the Lock Screen and the Action button.

struct CameraFace: View {
  let camera: Glance.Camera

  var body: some View {
    VStack(spacing: 6) {
      Group {
        if let file = camera.file, let image = Glance.open(file, longest: 300) {
          Image(uiImage: image).resizable().scaledToFit()
        } else {
          Image(systemName: "camera.aperture").resizable().scaledToFit().foregroundColor(Lamp.glow).padding(8)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      Text(camera.name).font(.caption.weight(.semibold)).foregroundColor(Lamp.ink).lineLimit(1).minimumScaleFactor(0.7)
    }
    .accessibilityElement()
    .accessibilityLabel(Text(camera.name))
  }
}

struct CamerasEntry: TimelineEntry {
  var date: Date
  var cameras: [Glance.Camera]
}

struct CamerasProvider: TimelineProvider {
  func placeholder(in context: Context) -> CamerasEntry { CamerasEntry(date: Date(), cameras: Self.pick(Glance())) }
  func getSnapshot(in context: Context, completion: @escaping (CamerasEntry) -> Void) {
    completion(CamerasEntry(date: Date(), cameras: Self.pick(Glance.read())))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<CamerasEntry>) -> Void) {
    completion(Timeline(entries: [CamerasEntry(date: Date(), cameras: Self.pick(Glance.read()))], policy: .never))
  }

  /// The favourites of the person, or the first cameras of the shelf while there are none.
  static func pick(_ g: Glance) -> [Glance.Camera] {
    g.cameras.isEmpty ? CameraEntity.all.prefix(4).map { Glance.Camera(id: $0.id, name: $0.name, file: nil) } : g.cameras
  }
}

struct CamerasView: View {
  @Environment(\.widgetFamily) private var family
  let entry: CamerasEntry

  var body: some View {
    if family == .systemMedium {
      HStack(spacing: 12) {
        ForEach(entry.cameras.prefix(4)) { c in
          Link(destination: Shared.link("camera", c.id)) { CameraFace(camera: c) }
        }
      }
      .padding(16)
      .ground(Lamp.ground)
    } else {
      OneCameraView(camera: entry.cameras.first)
    }
  }
}

struct OneCameraView: View {
  @Environment(\.widgetFamily) private var family
  let camera: Glance.Camera?

  var body: some View {
    if family == .accessoryCircular {
      ZStack {
        AccessoryWidgetBackground()
        Image(systemName: "camera.aperture").font(.title2).widgetAccentable()
      }
      .accessibilityElement()
      .accessibilityLabel(Text(camera?.name ?? "yfcm"))
      .widgetURL(Shared.link("camera", camera?.id ?? ""))
      .ground(.clear)
    } else {
      Group { if let camera { CameraFace(camera: camera) } else { Lens() } }
        .padding(16)
        .widgetURL(Shared.link("camera", camera?.id ?? ""))
        .ground(Lamp.ground)
    }
  }
}

struct CamerasWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "cameras", provider: CamerasProvider()) { CamerasView(entry: $0) }
      .configurationDisplayName("Favourite cameras")
      .description("Opens yfcm with one of your favourites.")
      .supportedFamilies([.systemMedium, .systemSmall, .accessoryCircular])
      .contentMarginsDisabled()
  }
}

// MARK: a camera of choice

@available(iOS 17.0, *)
struct WidgetCamera: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "One camera"
  static let description = IntentDescription("The camera that this widget opens.")

  @Parameter(title: "Camera") var camera: CameraEntity?
}

@available(iOS 17.0, *)
struct OneCameraEntry: TimelineEntry {
  var date: Date
  var camera: Glance.Camera?
}

@available(iOS 17.0, *)
struct OneCameraProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> OneCameraEntry { OneCameraEntry(date: Date(), camera: nil) }
  func snapshot(for configuration: WidgetCamera, in context: Context) async -> OneCameraEntry { now(configuration) }
  func timeline(for configuration: WidgetCamera, in context: Context) async -> Timeline<OneCameraEntry> {
    Timeline(entries: [now(configuration)], policy: .never)
  }

  private func now(_ configuration: WidgetCamera) -> OneCameraEntry {
    let g = Glance.read()
    guard let c = configuration.camera else { return OneCameraEntry(date: Date(), camera: CamerasProvider.pick(g).first) }
    // Its drawing is there when it is one of the favourites.
    let drawn = g.cameras.first { $0.id == c.id }
    return OneCameraEntry(date: Date(), camera: drawn ?? Glance.Camera(id: c.id, name: c.name, file: nil))
  }
}

@available(iOS 17.0, *)
struct OneCameraWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "one", intent: WidgetCamera.self, provider: OneCameraProvider()) { entry in
      OneCameraView(camera: entry.camera)
    }
    .configurationDisplayName("One camera")
    .description("Opens yfcm with the camera that you choose.")
    .supportedFamilies([.systemSmall, .accessoryCircular])
    .contentMarginsDisabled()
  }
}

// MARK: controls

/// Opens the camera, also on a locked phone.
@available(iOS 18.0, *)
struct CaptureControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: "io.github.qap1.yfcm.capture") {
      ControlWidgetButton(action: CaptureIntent()) { Label("yfcm", systemImage: "camera") }
    }
    .displayName("yfcm")
    .description("Opens the camera, also while the phone is locked.")
  }
}

@available(iOS 18.0, *)
struct ControlCamera: ControlConfigurationIntent {
  static let title: LocalizedStringResource = "One camera"
  static let description = IntentDescription("The camera that this button opens.")

  @Parameter(title: "Camera") var camera: CameraEntity?
}

@available(iOS 18.0, *)
struct OneCameraControl: ControlWidget {
  var body: some ControlWidgetConfiguration {
    AppIntentControlConfiguration(kind: "io.github.qap1.yfcm.camera", intent: ControlCamera.self) { chosen in
      ControlWidgetButton(action: OpenCameraIntent(camera: chosen.camera ?? CameraEntity(id: "", name: "yfcm", note: ""))) {
        Label(chosen.camera?.name ?? "yfcm", systemImage: "camera.aperture")
      }
    }
    .displayName("One camera")
    .description("Opens yfcm with the camera that you choose.")
    .promptsForUserConfiguration()
  }
}
