import Flutter
import Photos
import PhotosUI
import UIKit

/// The photos of the iPhone, only to look at. Nothing is copied, changed or deleted. A photo is copied into the cache only
/// when somebody edits it.
final class Library: NSObject, FlutterStreamHandler, PHPhotoLibraryChangeObserver {
  /// What was found, and where each photo stands in it. Only used on `work`.
  private var all: PHFetchResult<PHAsset>?
  private var at: [String: Int] = [:]
  private let work = DispatchQueue(label: "yfcm.library", qos: .userInitiated)
  private let pack = DispatchQueue(label: "yfcm.library.pack", qos: .userInitiated, attributes: .concurrent)

  private var sink: FlutterEventSink?
  private var soon: DispatchWorkItem?

  func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "access": access(args["ask"] as? Bool ?? false, result)
    case "list": work.async { RollDoors.say(result, self.list()) }
    case "small": small(args["id"] as? String ?? "", args["px"] as? Int ?? 256, result)
    case "file": file(args["id"] as? String ?? "", args["film"] as? Bool ?? false, args["folder"] as? String ?? "", result)
    case "more": more(result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  // ---- what yfcm may see

  private static func name(_ s: PHAuthorizationStatus) -> String {
    switch s {
    case .notDetermined: return "ask"
    case .limited: return "some"
    case .authorized: return "all"
    default: return "refused"
    }
  }

  private func access(_ ask: Bool, _ result: @escaping FlutterResult) {
    let now = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    guard ask, now == .notDetermined else { return result(Self.name(now)) }
    PHPhotoLibrary.requestAuthorization(for: .readWrite) { RollDoors.say(result, Self.name($0)) }
  }

  private func more(_ result: @escaping FlutterResult) {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    guard var top = scenes.compactMap({ $0.keyWindow }).first?.rootViewController else { return result(nil) }
    while let next = top.presentedViewController { top = next }
    PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top) { _ in RollDoors.say(result, nil) }
  }

  // ---- the photos

  /// All of them, the newest first, as three rows of the same length.
  private func list() -> [String: Any] {
    let wish = PHFetchOptions()
    wish.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    wish.predicate = NSPredicate(
      format: "mediaType = %d OR mediaType = %d", PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
    let found = PHAsset.fetchAssets(with: wish)
    var ids: [String] = [], times: [Int64] = [], films: [UInt8] = [], places: [String: Int] = [:]
    ids.reserveCapacity(found.count)
    times.reserveCapacity(found.count)
    films.reserveCapacity(found.count)
    places.reserveCapacity(found.count)
    found.enumerateObjects { asset, i, _ in
      ids.append(asset.localIdentifier)
      times.append(Int64(((asset.creationDate ?? asset.modificationDate)?.timeIntervalSince1970 ?? 0) * 1000))
      films.append(asset.mediaType == .video ? 1 : 0)
      places[asset.localIdentifier] = i
    }
    all = found
    at = places
    return [
      "ids": ids,
      "times": FlutterStandardTypedData(int64: times.withUnsafeBufferPointer { Data(buffer: $0) }),
      "films": FlutterStandardTypedData(bytes: Data(films)),
    ]
  }

  private func asset(_ id: String) -> PHAsset? {
    if let i = at[id], let all, i < all.count { return all.object(at: i) }
    return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
  }

  private func small(_ id: String, _ px: Int, _ result: @escaping FlutterResult) {
    work.async { [self] in
      guard let asset = self.asset(id) else { return RollDoors.say(result, nil) }
      let how = PHImageRequestOptions()
      // First what lies ready, then the sharp one. A photo that is only in the cloud keeps the first.
      how.deliveryMode = .opportunistic
      how.resizeMode = .fast
      how.isNetworkAccessAllowed = false
      var best: UIImage?
      var done = false
      // It answers on the main thread, one time or two.
      PHImageManager.default().requestImage(
        for: asset, targetSize: CGSize(width: px, height: px), contentMode: .aspectFill, options: how
      ) { [pack] image, info in
        best = image ?? best
        if done || info?[PHImageResultIsDegradedKey] as? Bool == true { return }
        done = true
        guard let picture = best else { return RollDoors.say(result, nil) }
        pack.async {
          RollDoors.say(result, picture.jpegData(compressionQuality: 0.86).map { FlutterStandardTypedData(bytes: $0) })
        }
      }
    }
  }

  private func file(_ id: String, _ film: Bool, _ folder: String, _ result: @escaping FlutterResult) {
    work.async { [self] in
      guard let asset = self.asset(id) else { return RollDoors.say(result, nil) }
      let parts = PHAssetResource.assetResources(for: asset)
      // What was changed in the photos of the system is what the person sees there.
      let wanted: [PHAssetResourceType] = film ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo, .alternatePhoto]
      guard let part = wanted.lazy.compactMap({ kind in parts.first { $0.type == kind } }).first else {
        return RollDoors.say(result, nil)
      }
      let end = (part.originalFilename as NSString).pathExtension.lowercased()
      let to = URL(fileURLWithPath: folder).appendingPathComponent("library-\(UUID().uuidString).\(end.isEmpty ? (film ? "mov" : "jpg") : end)")
      let how = PHAssetResourceRequestOptions()
      // Only the person who taps it wants it, and the system brings it from its own cloud.
      how.isNetworkAccessAllowed = true
      PHAssetResourceManager.default().writeData(for: part, toFile: to, options: how) { error in
        if error != nil { try? FileManager.default.removeItem(at: to) }
        RollDoors.say(result, error == nil ? to.path : nil)
      }
    }
  }

  // ---- changes

  func onListen(withArguments _: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    PHPhotoLibrary.shared().register(self)
    return nil
  }

  func onCancel(withArguments _: Any?) -> FlutterError? {
    sink = nil
    PHPhotoLibrary.shared().unregisterChangeObserver(self)
    return nil
  }

  /// Many changes come at once. The page needs to hear of them one time.
  func photoLibraryDidChange(_: PHChange) {
    DispatchQueue.main.async { [self] in
      soon?.cancel()
      let next = DispatchWorkItem { [weak self] in self?.sink?(nil) }
      soon = next
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: next)
    }
  }
}
