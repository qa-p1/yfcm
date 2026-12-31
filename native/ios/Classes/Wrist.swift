import Flutter
import WatchConnectivity

/// The way to the app on a watch. It carries messages in both directions and knows nothing of what they say:
/// `lib/around/remote/watch.dart` and `ios/Watch/Phone.swift` do.
final class Wrist: NSObject, FlutterStreamHandler, WCSessionDelegate {
  private static var one: Wrist?
  private var sink: FlutterEventSink?

  static func start(_ registrar: FlutterPluginRegistrar) {
    // An iPad has no watch.
    guard WCSession.isSupported() else { return }
    let me = Wrist()
    one = me
    FlutterEventChannel(name: "yfcm/watch/heard", binaryMessenger: registrar.messenger()).setStreamHandler(me)
    FlutterMethodChannel(name: "yfcm/watch", binaryMessenger: registrar.messenger())
      .setMethodCallHandler { [weak me] call, result in me?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard call.method == "say", let data = (call.arguments as? FlutterStandardTypedData)?.data else {
      return result(FlutterMethodNotImplemented)
    }
    let session = WCSession.default
    guard session.activationState == .activated, session.isReachable else {
      return result(FlutterError(code: "away", message: nil, details: nil))
    }
    session.sendMessageData(data, replyHandler: nil) { NSLog("yfcm: the watch did not hear it: %@", $0.localizedDescription) }
    result(nil)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    // Only now, because a message that nobody hears is lost.
    WCSession.default.delegate = self
    WCSession.default.activate()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func tell(_ what: Any) {
    DispatchQueue.main.async { self.sink?(what) }
  }

  // MARK: the session, on a thread of its own

  func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
  func sessionDidBecomeInactive(_ session: WCSession) {}
  /// The person changed to another watch.
  func sessionDidDeactivate(_ session: WCSession) { session.activate() }

  func sessionReachabilityDidChange(_ session: WCSession) {
    if !session.isReachable { tell(false) }
  }

  func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
    tell(FlutterStandardTypedData(bytes: messageData))
  }
}
