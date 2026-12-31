#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

// One file for iPhones and Macs, as those of the five doors. `tool/check.sh` compares them.

/// What the roll asks the system for: a lock, what is in a picture, where the device is, the other yf apps, and on an
/// iPhone its photos.
enum RollDoors {
  /// Nobody else holds on to them.
  private static var kept: [AnyObject] = []

  static func open(_ messenger: FlutterBinaryMessenger) {
    let locked = PrivateDoor(), sight = Sight(), place = PlaceDoor(), friends = Friends()
    kept = [locked, sight, place, friends]
    let all: [(String, (FlutterMethodCall, @escaping FlutterResult) -> Void)] = [
      ("yfcm/private", locked.handle), ("yfcm/sight", sight.handle), ("yfcm/place", place.handle), ("yfcm/friends", friends.handle),
    ]
    for (name, handle) in all {
      FlutterMethodChannel(name: name, binaryMessenger: messenger).setMethodCallHandler(handle)
    }
    #if os(iOS)
      let library = Library()
      kept.append(library)
      FlutterMethodChannel(name: "yfcm/library", binaryMessenger: messenger).setMethodCallHandler(library.handle)
      FlutterEventChannel(name: "yfcm/library/changes", binaryMessenger: messenger).setStreamHandler(library)
    #endif
  }

  /// Answers on the main thread, as Flutter wants it.
  static func say(_ result: @escaping FlutterResult, _ what: Any?) {
    if Thread.isMainThread { return result(what) }
    DispatchQueue.main.async { result(what) }
  }
}
