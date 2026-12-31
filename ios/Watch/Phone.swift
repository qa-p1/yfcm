import Foundation
import UIKit
import WatchConnectivity
import WatchKit

/// The iPhone, seen from the watch. A message is four bytes with the length of its head, the head as JSON, then bytes:
/// `lib/around/remote/watch.dart` is the other side, and `lib/around/remote/said.dart` says what the words mean.
@MainActor
final class Phone: NSObject, ObservableObject {
  struct Camera: Identifiable, Hashable {
    var id: String
    var name: String
  }

  @Published private(set) var picture: UIImage?
  @Published private(set) var there = false
  @Published private(set) var runs = false
  @Published private(set) var camera = Camera(id: "", name: "")
  @Published private(set) var cameras: [Camera] = []
  @Published private(set) var timer = 0
  @Published private(set) var countdown = 0
  @Published private(set) var canTurn = false
  @Published private(set) var trouble: String?
  @Published private(set) var zoom = 1.0
  @Published private(set) var least = 1.0
  @Published private(set) var most = 1.0

  private var presses = -1
  private var asked: Task<Void, Never>?

  override init() {
    super.init()
    WCSession.default.delegate = self
    WCSession.default.activate()
  }

  /// Until the iPhone answers, because yfcm may not be open there yet.
  func hello() {
    asked?.cancel()
    asked = Task { [weak self] in
      while !Task.isCancelled {
        guard let self else { return }
        self.say(["kind": "hello", "name": WKInterfaceDevice.current().name])
        self.there = false
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        if self.there { return }
      }
    }
  }

  func shoot() { act("press") }
  func turn() { act("turn") }
  func use(_ c: Camera) { act("camera", c.id) }

  func nextTimer() {
    let all = [0, 3, 10]
    timer = all.first { $0 > timer } ?? 0
    act("timer", timer)
  }

  func zoom(to z: Double) {
    let now = max(least, min(z, most))
    guard abs(now - zoom) > 0.01 else { return }
    zoom = now
    act("zoom", now)
  }

  private func act(_ what: String, _ value: Any? = nil) {
    var m: [String: Any] = ["kind": "do", "do": what]
    if let value { m["v"] = value }
    say(m)
  }

  private func say(_ head: [String: Any]) {
    let session = WCSession.default
    guard session.activationState == .activated, session.isReachable,
      let json = try? JSONSerialization.data(withJSONObject: head)
    else {
      there = false
      return
    }
    var all = Data()
    withUnsafeBytes(of: UInt32(json.count).bigEndian) { all.append(contentsOf: $0) }
    all.append(json)
    session.sendMessageData(all, replyHandler: nil) { _ in
      Task { @MainActor [weak self] in self?.there = false }
    }
  }

  private func hear(_ all: Data) {
    let bytes = [UInt8](all.prefix(4))
    guard bytes.count == 4 else { return }
    let n = bytes.reduce(0) { $0 << 8 | Int($1) }
    guard all.count >= 4 + n,
      let head = (try? JSONSerialization.jsonObject(with: all.dropFirst(4).prefix(n))) as? [String: Any]
    else { return }
    there = true
    switch head["kind"] as? String {
    case "picture":
      // The iPhone sends the next one when it hears that this one is here.
      act("seen", head["n"] as? Int ?? 0)
      if let image = UIImage(data: all.dropFirst(4 + n)) { picture = image }
    case "said": read(head)
    default: break
    }
  }

  private func read(_ j: [String: Any]) {
    func number(_ key: String, _ usual: Double) -> Double { (j[key] as? NSNumber)?.doubleValue ?? usual }
    runs = j["runs"] as? Bool ?? false
    camera = Camera(id: j["camera"] as? String ?? "", name: j["cameraName"] as? String ?? "")
    timer = Int(number("timer", 0))
    countdown = Int(number("countdown", 0))
    canTurn = j["canTurn"] as? Bool ?? false
    trouble = j["trouble"] as? String
    zoom = number("zoom", 1)
    least = number("least", 1)
    most = max(least, number("most", 1))
    // The list comes only once, with the first answer.
    if let all = j["cameras"] as? [[String]] {
      cameras = all.compactMap { $0.count == 2 ? Camera(id: $0[0], name: $0[1]) : nil }
    }
    let now = Int(number("presses", 0))
    if presses >= 0, now > presses { WKInterfaceDevice.current().play(.click) }
    presses = now
  }
}

/// The system calls these on a thread of its own.
extension Phone: WCSessionDelegate {
  nonisolated func session(
    _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
  ) {
    Task { @MainActor in self.hello() }
  }

  nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
    let reachable = session.isReachable
    Task { @MainActor in
      if reachable { self.hello() } else { self.there = false }
    }
  }

  nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
    Task { @MainActor in self.hear(messageData) }
  }
}
