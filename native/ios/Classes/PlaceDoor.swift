import CoreLocation
import Foundation

#if os(iOS)
  import Flutter
#else
  import FlutterMacOS
#endif

/// Where the device is, only while the person has places on and yfcm is open. It comes from the system and goes nowhere.
final class PlaceDoor: NSObject, CLLocationManagerDelegate {
  /// Made when it is needed first. It wants the main thread, where all calls of Dart come in.
  private lazy var places: CLLocationManager = {
    let p = CLLocationManager()
    p.delegate = self
    p.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    // Enough for a photo, and kind to the battery.
    p.distanceFilter = 30
    return p
  }()
  private var follows = false
  private var waiting: [FlutterResult] = []

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "can": result(true)
    case "allow":
      if places.authorizationStatus == .notDetermined {
        waiting.append(result)
        places.requestWhenInUseAuthorization()
      } else {
        state(result)
      }
    case "follow":
      follows = (call.arguments as? [String: Any])?["on"] as? Bool ?? false
      follow()
      result(nil)
    case "here": result(here())
    default: result(FlutterMethodNotImplemented)
    }
  }

  private var may: Bool {
    #if os(iOS)
      return places.authorizationStatus == .authorizedWhenInUse || places.authorizationStatus == .authorizedAlways
    #else
      return places.authorizationStatus == .authorizedAlways
    #endif
  }

  private func state(_ result: @escaping FlutterResult) {
    let ok = may
    // This one may take a while, and the system complains when the main thread asks it.
    DispatchQueue.global(qos: .userInitiated).async {
      RollDoors.say(result, CLLocationManager.locationServicesEnabled() ? (ok ? "ok" : "refused") : "off")
    }
  }

  private func follow() {
    if follows && may { places.startUpdatingLocation() } else if !follows { places.stopUpdatingLocation() }
  }

  private func here() -> [Double]? {
    guard follows, may, let at = places.location, at.horizontalAccuracy >= 0, at.horizontalAccuracy < 5000,
      Date().timeIntervalSince(at.timestamp) < 120
    else { return nil }
    return [at.coordinate.latitude, at.coordinate.longitude]
  }

  func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    // It is called once at the start as well, before anybody was asked.
    guard manager.authorizationStatus != .notDetermined else { return }
    follow()
    let all = waiting
    waiting = []
    all.forEach { state($0) }
  }

  func locationManager(_: CLLocationManager, didUpdateLocations _: [CLLocation]) {}
  func locationManager(_: CLLocationManager, didFailWithError _: Error) {}
}
