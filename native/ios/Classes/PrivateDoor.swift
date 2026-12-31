import Foundation
import LocalAuthentication
import Photos
import Security

#if os(iOS)
  import Flutter
  import UIKit
#else
  import AppKit
  import FlutterMacOS
#endif

/// The lock of the private album: a secret that the key store of the device gives back only for the face or the finger of
/// the person, and a curtain before the pictures of open apps. The code of the album is made in Rust and never comes here.
final class PrivateDoor: NSObject {
  /// The key store waits for the person, so it is asked away from the main thread.
  private let work = DispatchQueue(label: "yfcm.private", qos: .userInitiated)
  private var hidden = false

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "can": work.async { RollDoors.say(result, Self.can()) }
    case "keep":
      let secret = (args["secret"] as? FlutterStandardTypedData)?.data ?? Data()
      work.async { RollDoors.say(result, !secret.isEmpty && Self.keep(secret)) }
    case "give":
      let why = args["why"] as? String ?? "Open your private album"
      work.async { RollDoors.say(result, Self.give(why).map { FlutterStandardTypedData(bytes: $0) }) }
    case "drop":
      work.async {
        Self.drop()
        RollDoors.say(result, nil)
      }
    case "curtain":
      hidden = args["on"] as? Bool ?? false
      draw()
      result(nil)
    case "forget":
      forget(args["names"] as? [String] ?? [], args["times"] as? [Int] ?? []) { RollDoors.say(result, $0) }
    default: result(FlutterMethodNotImplemented)
    }
  }

  // ---- face and finger

  private static func can() -> String? {
    let who = LAContext()
    guard who.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
    #if os(macOS)
      // An app that is signed for one machine only has no such place in the key store. Then the code is the only way.
      guard put(Data([1]), as: "trial") else { return nil }
      SecItemDelete(item("trial") as CFDictionary)
    #endif
    switch who.biometryType {
    case .faceID: return "face"
    case .touchID: return "finger"
    default: return "either"
    }
  }

  private static func item(_ account: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "yfcm.private",
      kSecAttrAccount as String: account,
      kSecUseDataProtectionKeychain as String: true,
    ]
  }

  /// It never leaves this device, not in a backup either, and ends when somebody adds a face or a finger.
  private static func put(_ secret: Data, as account: String) -> Bool {
    SecItemDelete(item(account) as CFDictionary)
    guard
      let only = SecAccessControlCreateWithFlags(
        nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
    else { return false }
    var new = item(account)
    new[kSecAttrAccessControl as String] = only
    new[kSecValueData as String] = secret
    return SecItemAdd(new as CFDictionary, nil) == errSecSuccess
  }

  private static func keep(_ secret: Data) -> Bool { put(secret, as: "album") }
  private static func drop() { SecItemDelete(item("album") as CFDictionary) }

  /// Asks for the face or the finger. Nil when it was not the person, or they said no.
  private static func give(_ why: String) -> Data? {
    let who = LAContext()
    who.localizedReason = why
    // The way back is the code of the album, on the page itself, and not the one of the phone.
    who.localizedFallbackTitle = ""
    var ask = item("album")
    ask[kSecReturnData as String] = true
    ask[kSecMatchLimit as String] = kSecMatchLimitOne
    ask[kSecUseAuthenticationContext as String] = who
    var found: CFTypeRef?
    guard SecItemCopyMatching(ask as CFDictionary, &found) == errSecSuccess else { return nil }
    return found as? Data
  }

  // ---- the curtain

  #if os(iOS)
    private var cover: UIView?
    private var watches = false

    /// The system takes a picture of the app when it goes to the back. It gets a curtain. While somebody records or
    /// mirrors the screen it is there as well. A screenshot cannot be stopped on an iPhone.
    private func draw() {
      if hidden, !watches {
        watches = true
        let all = NotificationCenter.default
        all.addObserver(self, selector: #selector(away), name: UIApplication.willResignActiveNotification, object: nil)
        all.addObserver(self, selector: #selector(back), name: UIApplication.didBecomeActiveNotification, object: nil)
        all.addObserver(self, selector: #selector(back), name: UIScreen.capturedDidChangeNotification, object: nil)
      }
      back()
    }

    @objc private func away() { if hidden { hang() } }

    @objc private func back() {
      if hidden && UIScreen.main.isCaptured { return hang() }
      cover?.removeFromSuperview()
      cover = nil
    }

    private func hang() {
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      guard cover == nil, let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
      else { return }
      let c = UIView(frame: window.bounds)
      c.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      c.backgroundColor = .systemBackground
      let sign = UIImageView(image: UIImage(systemName: "lock.fill"))
      sign.tintColor = .secondaryLabel
      sign.contentMode = .scaleAspectFit
      sign.frame = CGRect(x: c.bounds.midX - 24, y: c.bounds.midY - 24, width: 48, height: 48)
      sign.autoresizingMask = [.flexibleTopMargin, .flexibleBottomMargin, .flexibleLeftMargin, .flexibleRightMargin]
      c.addSubview(sign)
      window.addSubview(c)
      cover = c
    }
  #else
    /// Other programs that take pictures of the screen see nothing of the window.
    private func draw() {
      for window in NSApplication.shared.windows { window.sharingType = hidden ? .none : .readOnly }
    }
  #endif

  // ---- finished copies among the photos of the system

  /// Asks the system to delete copies that yfcm has put there. The system asks the person itself.
  private func forget(_ names: [String], _ times: [Int], _ done: @escaping (Int) -> Void) {
    guard !names.isEmpty, names.count == times.count else { return done(0) }
    PHPhotoLibrary.requestAuthorization(for: .readWrite) { [work] status in
      guard status == .authorized || status == .limited else { return done(0) }
      work.async {
        var found: [PHAsset] = []
        for (name, time) in zip(names, times) {
          let at = Date(timeIntervalSince1970: Double(time) / 1000)
          let near = PHFetchOptions()
          near.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@", at.addingTimeInterval(-2) as NSDate, at.addingTimeInterval(2) as NSDate)
          PHAsset.fetchAssets(with: near).enumerateObjects { asset, _, _ in
            if PHAssetResource.assetResources(for: asset).contains(where: { $0.originalFilename == name }) { found.append(asset) }
          }
        }
        let gone = found
        guard !gone.isEmpty else { return done(0) }
        PHPhotoLibrary.shared().performChanges({ PHAssetChangeRequest.deleteAssets(gone as NSArray) }) { ok, _ in
          done(ok ? gone.count : 0)
        }
      }
    }
  }
}
