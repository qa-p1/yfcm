import AppIntents
import Foundation

/// One of the 88 cameras, for shortcuts, widgets and controls. Cameras that a person made stay in the app.
struct CameraEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"
  static let defaultQuery = CameraQuery()

  let id: String
  let name: String
  let note: String

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(note)") }

  /// Out of the same file that the app reads. The widgets carry a copy, because they may look only into their own folder.
  static let all: [CameraEntity] = {
    let inApp = Bundle.main.bundleURL.appendingPathComponent("Frameworks/App.framework/flutter_assets/assets/cameras.jsonl")
    let file = Bundle.main.url(forResource: "cameras", withExtension: "jsonl") ?? inApp
    let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    return text.split(separator: "\n").compactMap { line in
      guard let j = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
        let id = j["id"] as? String, let name = j["name"] as? String
      else { return nil }
      return CameraEntity(id: id, name: name, note: j["note"] as? String ?? "")
    }
  }()
}

struct CameraQuery: EntityStringQuery {
  func entities(for identifiers: [String]) async throws -> [CameraEntity] {
    CameraEntity.all.filter { identifiers.contains($0.id) }
  }
  func entities(matching string: String) async throws -> [CameraEntity] {
    CameraEntity.all.filter { $0.name.localizedCaseInsensitiveContains(string) || $0.note.localizedCaseInsensitiveContains(string) }
  }
  func suggestedEntities() async throws -> [CameraEntity] { CameraEntity.all }
}

/// A control in Control Center and the app both know this one. It always runs in the app, because it opens the app.
struct OpenCameraIntent: AppIntent {
  static let title: LocalizedStringResource = "Open a camera"
  static let description = IntentDescription("Opens yfcm with one of its cameras.")
  static let openAppWhenRun = true

  @Parameter(title: "Camera") var camera: CameraEntity

  static var parameterSummary: some ParameterSummary { Summary("Open \(\.$camera)") }

  init() {}
  init(camera: CameraEntity) { self.camera = camera }

  @MainActor func perform() async throws -> some IntentResult {
    #if !YFCM_WIDGETS
      Extras.hand([Shared.link("camera", camera.id).absoluteString])
    #endif
    return .result()
  }
}
