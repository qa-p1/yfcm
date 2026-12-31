import AppIntents

/// Opens the camera of yfcm from the Lock Screen, Control Center and the Action button. The system wants the same intent in
/// the app, in the control and in the camera of the Lock Screen. On a locked phone it opens that camera, else the app.
@available(iOS 18.0, *)
struct CaptureIntent: CameraCaptureIntent {
  typealias AppContext = LockedLook

  static let title: LocalizedStringResource = "Open the camera of yfcm"
  static let description = IntentDescription("Opens yfcm with the camera that was used last.")

  @MainActor
  func perform() async throws -> some IntentResult {
    .result()
  }
}
