import AppIntents
import UIKit
import UniformTypeIdentifiers
import yfcm_native

// What Shortcuts, Siri, Spotlight and the Action button can do with yfcm.

/// One of the 88 cameras. Cameras that a person made stay in the app.
struct CameraEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Camera"
  static let defaultQuery = CameraQuery()

  let id: String
  let name: String
  let note: String

  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(note)") }

  /// Out of the same file that the app reads.
  static let all: [CameraEntity] = {
    let path = "Frameworks/App.framework/flutter_assets/assets/cameras.jsonl"
    let text = (try? String(contentsOf: Bundle.main.bundleURL.appendingPathComponent(path), encoding: .utf8)) ?? ""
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

private func link(_ what: String, _ words: [String: String] = [:]) -> String {
  var c = URLComponents()
  c.scheme = "yfcm"
  c.host = what
  if !words.isEmpty { c.queryItems = words.map { URLQueryItem(name: $0.key, value: $0.value) } }
  return c.string ?? "yfcm://\(what)"
}

struct ShootIntent: AppIntent {
  static let title: LocalizedStringResource = "Take a photo"
  static let description = IntentDescription("Opens yfcm and takes a photo, with the camera in use or with another one.")
  static let openAppWhenRun = true

  @Parameter(title: "Camera") var camera: CameraEntity?

  static var parameterSummary: some ParameterSummary { Summary("Take a photo with \(\.$camera)") }

  @MainActor func perform() async throws -> some IntentResult {
    Extras.hand([link("shoot", camera.map { ["camera": $0.id] } ?? [:])])
    return .result()
  }
}

struct OpenCameraIntent: AppIntent {
  static let title: LocalizedStringResource = "Open a camera"
  static let description = IntentDescription("Opens yfcm with one of its cameras.")
  static let openAppWhenRun = true

  @Parameter(title: "Camera") var camera: CameraEntity

  static var parameterSummary: some ParameterSummary { Summary("Open \(\.$camera)") }

  @MainActor func perform() async throws -> some IntentResult {
    Extras.hand([Shared.link("camera", camera.id).absoluteString])
    return .result()
  }
}

struct FilmIntent: AppIntent {
  static let title: LocalizedStringResource = "Film"
  static let description = IntentDescription("Opens yfcm ready to film.")
  static let openAppWhenRun = true

  @MainActor func perform() async throws -> some IntentResult {
    Extras.hand([link("film")])
    return .result()
  }
}

struct StealIntent: AppIntent {
  static let title: LocalizedStringResource = "Steal a look"
  static let description = IntentDescription("Makes a camera out of the look of a photo.")
  static let openAppWhenRun = true

  @Parameter(title: "Photos", supportedTypeIdentifiers: ["public.image"]) var photos: [IntentFile]

  static var parameterSummary: some ParameterSummary { Summary("Steal the look of \(\.$photos)") }

  @MainActor func perform() async throws -> some IntentResult {
    Extras.hand([link("steal")] + photos.prefix(6).compactMap { try? kept($0).path })
    return .result()
  }
}

struct DevelopIntent: AppIntent {
  static let title: LocalizedStringResource = "Develop a photo"
  static let description = IntentDescription("Puts the look of a camera on a photo and hands the new photo on. The photo itself stays as it is.")
  // The graphics card works only for an app on the screen.
  static let openAppWhenRun = true

  @Parameter(title: "Photo", supportedTypeIdentifiers: ["public.image"]) var photo: IntentFile
  @Parameter(title: "Camera") var camera: CameraEntity

  static var parameterSummary: some ParameterSummary { Summary("Develop \(\.$photo) with \(\.$camera)") }

  @MainActor func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
    for _ in 0..<50 where UIApplication.shared.applicationState != .active {
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    let from = try kept(photo), id = camera.id
    let name = from.deletingPathExtension().lastPathComponent + "-" + id + ".jpg"
    let to = from.deletingLastPathComponent().appendingPathComponent(name)
    let done = await Task.detached(priority: .userInitiated) { YfcmTool.develop(from, camera: id, to: to) }.value
    guard done else { throw Sorry.notDeveloped }
    return .result(value: IntentFile(fileURL: to, filename: name, type: .jpeg))
  }
}

enum Sorry: Error, CustomLocalizedStringResourceConvertible {
  case notDeveloped
  var localizedStringResource: LocalizedStringResource { "This photo could not be developed. Try another one." }
}

/// A copy in a folder of its own. The file of a shortcut is gone when the shortcut ends.
private func kept(_ file: IntentFile) throws -> URL {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let name = file.filename.replacingOccurrences(of: "/", with: " ")
  let to = folder.appendingPathComponent(name.isEmpty ? "photo.jpg" : name)
  try file.data.write(to: to)
  return to
}

struct YfcmShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: ShootIntent(), phrases: ["Take a photo with \(.applicationName)", "Shoot with \(.applicationName)"],
      shortTitle: "Take a photo", systemImageName: "camera")
    AppShortcut(
      intent: OpenCameraIntent(), phrases: ["Open \(\.$camera) in \(.applicationName)", "Open a camera in \(.applicationName)"],
      shortTitle: "Open a camera", systemImageName: "camera.aperture")
    AppShortcut(
      intent: FilmIntent(), phrases: ["Film with \(.applicationName)"], shortTitle: "Film", systemImageName: "video")
    AppShortcut(
      intent: DevelopIntent(), phrases: ["Develop a photo with \(.applicationName)"], shortTitle: "Develop a photo",
      systemImageName: "photo")
    AppShortcut(
      intent: StealIntent(), phrases: ["Steal a look with \(.applicationName)"], shortTitle: "Steal a look",
      systemImageName: "eyedropper")
  }
}
