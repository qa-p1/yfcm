import AVFoundation
import CoreImage
import Speech
import Vision

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

// One file for iPhones and Macs, kept twice because each of them builds only its own folder.

/// Smiles, raised hands and a word that shoot. Everything is understood on the device. Dart asks over `yfcm/senses` and hears
/// over `yfcm/senses/felt`, and only while it listens is anything looked at or listened to.
/// `lib/around/hands_free/senses.dart` is the other side.
final class Senses: NSObject, FlutterStreamHandler {
  /// How the device is held: the angle that makes the picture upright. The camera of a phone says it, a Mac stands still.
  static var angle: Int {
    get { hold.withLock { turned } }
    set { hold.withLock { turned = newValue } }
  }

  private static let hold = NSLock()
  #if os(iOS)
    private static var turned = 90
  #else
    private static var turned = 0
  #endif
  private static var eyes: Eyes?
  private static var one: Senses?

  private var sink: FlutterEventSink?
  private var ears: Ears?

  static func start(_ messenger: FlutterBinaryMessenger) {
    let me = Senses()
    one = me
    FlutterEventChannel(name: "yfcm/senses/felt", binaryMessenger: messenger).setStreamHandler(me)
    FlutterMethodChannel(name: "yfcm/senses", binaryMessenger: messenger).setMethodCallHandler { call, result in
      guard call.method == "here" else { return result(FlutterMethodNotImplemented) }
      result(["smile", "hand"] + (Ears.recognizer("") == nil ? [] : ["word"]))
    }
  }

  /// Every frame of the camera comes by here. Costs nothing while nobody looks.
  static func see(_ frame: CVPixelBuffer) {
    hold.lock()
    let now = eyes, by = turned
    hold.unlock()
    now?.see(frame, by)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    let wish = arguments as? [String: Any] ?? [:]
    let smile = wish["smile"] as? Bool ?? false, hand = wish["hand"] as? Bool ?? false
    let word = wish["word"] as? String ?? ""
    sink = events
    if smile || hand {
      let new = Eyes(smile: smile, hand: hand) { [weak self] in self?.tell($0) }
      Self.hold.withLock { Self.eyes = new }
    }
    if !word.isEmpty {
      let new = Ears(word: word, language: wish["language"] as? String ?? "") { [weak self] in self?.tell($0) }
      ears = new
      new.start()
    }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    Self.hold.withLock { Self.eyes = nil }
    ears?.stop()
    ears = nil
    return nil
  }

  private func tell(_ what: Any) {
    DispatchQueue.main.async { self.sink?(what) }
  }
}

/// Looks at a few frames each second.
private final class Eyes {
  private let smile: Bool
  private let hand: Bool
  private let tell: (Any) -> Void
  private let queue = DispatchQueue(label: "yfcm.eyes", qos: .userInitiated)
  private let slot = NSLock()
  private var busy = false
  private var last = 0.0

  private lazy var faces = CIDetector(
    ofType: CIDetectorTypeFace, context: CIContext(options: [.cacheIntermediates: false]),
    options: [CIDetectorAccuracy: CIDetectorAccuracyLow, CIDetectorMinFeatureSize: 0.08])
  private lazy var hands: VNDetectHumanHandPoseRequest = {
    let r = VNDetectHumanHandPoseRequest()
    r.maximumHandCount = 4
    return r
  }()

  init(smile: Bool, hand: Bool, tell: @escaping (Any) -> Void) {
    self.smile = smile
    self.hand = hand
    self.tell = tell
  }

  func see(_ frame: CVPixelBuffer, _ angle: Int) {
    let now = ProcessInfo.processInfo.systemUptime
    slot.lock()
    let look = !busy && now - last > 0.15
    if look {
      busy = true
      last = now
    }
    slot.unlock()
    guard look else { return }
    queue.async { [self] in
      autoreleasepool { tell(find(frame, angle)) }
      slot.lock()
      busy = false
      slot.unlock()
    }
  }

  private func find(_ frame: CVPixelBuffer, _ angle: Int) -> [String: Any] {
    let up: CGImagePropertyOrientation
    switch (angle % 360 + 360) % 360 {
    case 90: up = .right
    case 180: up = .down
    case 270: up = .left
    default: up = .up
    }
    var out: [String: Any] = [:]
    if smile {
      // 640 points are enough for a face, and quick.
      let whole = CIImage(cvPixelBuffer: frame)
      let by = min(1, 640 / max(whole.extent.width, whole.extent.height, 1))
      let found = faces?.features(
        in: whole.transformed(by: CGAffineTransform(scaleX: by, y: by)),
        options: [CIDetectorImageOrientation: Int(up.rawValue), CIDetectorSmile: true])
      let all = found?.compactMap { $0 as? CIFaceFeature } ?? []
      out["faces"] = all.count
      out["smiling"] = all.filter(\.hasSmile).count
    }
    if hand {
      _ = try? VNImageRequestHandler(cvPixelBuffer: frame, orientation: up, options: [:]).perform([hands])
      out["hand"] = (hands.results ?? []).contains(where: Self.raised)
    }
    return out
  }

  /// An open hand with its fingers up: they are long, and over the wrist.
  private static func raised(_ seen: VNHumanHandPoseObservation) -> Bool {
    guard let all = try? seen.recognizedPoints(.all) else { return false }
    func at(_ name: VNHumanHandPoseObservation.JointName) -> CGPoint? {
      guard let p = all[name], p.confidence > 0.4 else { return nil }
      return p.location
    }
    guard let wrist = at(.wrist) else { return false }
    let fingers: [(VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName)] = [
      (.indexTip, .indexPIP), (.middleTip, .middlePIP), (.ringTip, .ringPIP), (.littleTip, .littlePIP),
    ]
    func far(_ p: CGPoint) -> CGFloat { hypot(p.x - wrist.x, p.y - wrist.y) }
    let long = fingers.filter { tip, middle in
      guard let t = at(tip), let m = at(middle) else { return false }
      // The picture is counted from below.
      return t.y > m.y && m.y > wrist.y && far(t) > far(m) * 1.15
    }
    return long.count >= 3
  }
}

/// Listens for one word. The sound goes to the part of the system that understands speech on the device, and nowhere else.
private final class Ears {
  private let word: String
  private let language: String
  private let tell: (Any) -> Void
  private let engine = AVAudioEngine()
  private var recognizer: SFSpeechRecognizer?
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var turn = 0
  private var on = false
  private var again: NSObjectProtocol?

  init(word: String, language: String, tell: @escaping (Any) -> Void) {
    self.word = Self.plain(word)
    self.language = language
    self.tell = tell
  }

  /// Null when this device cannot understand the language, or English, by itself.
  static func recognizer(_ language: String) -> SFSpeechRecognizer? {
    for locale in [language.isEmpty ? Locale.current : Locale(identifier: language), Locale(identifier: "en-US")] {
      if let r = SFSpeechRecognizer(locale: locale), r.supportsOnDeviceRecognition { return r }
    }
    return nil
  }

  private static func plain(_ s: String) -> String {
    s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
  }

  func start() {
    on = true
    SFSpeechRecognizer.requestAuthorization { [weak self] said in
      AVCaptureDevice.requestAccess(for: .audio) { ok in
        DispatchQueue.main.async {
          guard let self, self.on else { return }
          guard said == .authorized, ok else { return self.refused() }
          self.listen()
        }
      }
    }
  }

  func stop() {
    on = false
    if let again { NotificationCenter.default.removeObserver(again) }
    again = nil
    silence()
    #if os(iOS)
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    #endif
  }

  private func refused() { tell(FlutterError(code: "refused", message: nil, details: nil)) }

  private func silence() {
    turn += 1
    task?.cancel()
    task = nil
    request?.endAudio()
    request = nil
    if engine.isRunning {
      engine.inputNode.removeTap(onBus: 0)
      engine.stop()
    }
  }

  private func listen() {
    recognizer = Self.recognizer(language)
    guard recognizer != nil else { return refused() }
    #if os(iOS)
      let session = AVAudioSession.sharedInstance()
      // Music goes on, and the sound of films is not changed.
      try? session.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker])
      try? session.setActive(true)
    #endif
    let node = engine.inputNode, format = node.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { return refused() }
    node.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] sound, _ in self?.request?.append(sound) }
    engine.prepare()
    do { try engine.start() } catch {
      node.removeTap(onBus: 0)
      return refused()
    }
    if again == nil {
      // Another microphone was plugged in, or a call is over.
      again = NotificationCenter.default.addObserver(
        forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
      ) { [weak self] _ in
        guard let self, self.on else { return }
        self.engine.inputNode.removeTap(onBus: 0)
        self.silence()
        self.listen()
      }
    }
    next()
  }

  /// A new ear after each word and each minute, so that nothing that was said before stays in it.
  private func next() {
    guard on, let recognizer else { return }
    turn += 1
    let mine = turn
    task?.cancel()
    request?.endAudio()
    let new = SFSpeechAudioBufferRecognitionRequest()
    new.requiresOnDeviceRecognition = true
    new.shouldReportPartialResults = true
    new.contextualStrings = [word]
    new.taskHint = .confirmation
    request = new
    task = recognizer.recognitionTask(with: new) { [weak self] result, error in
      let heard = result.map { Self.plain($0.bestTranscription.formattedString) }
      let over = error != nil || result?.isFinal == true
      DispatchQueue.main.async {
        guard let self, self.on, self.turn == mine else { return }
        if let heard, heard.contains(self.word) {
          self.tell(["word": true])
          self.next()
        } else if over {
          // Silence is an error too. A short rest, so that a real one does not turn into a loop.
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if self.turn == mine { self.next() } }
        }
      }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 55) { [weak self] in
      if let self, self.turn == mine { self.next() }
    }
  }
}
