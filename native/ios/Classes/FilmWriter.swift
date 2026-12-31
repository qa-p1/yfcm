import AVFoundation
import CoreMedia
import VideoToolbox

/// Writes films for Rust with the codecs of the system. The same file is in ios and macos.
enum Films {
  static func start() {
    var films = YfcmFilms(
      kinds: nil,
      begin: { path, spec in
        guard let path, let spec else { return nil }
        let data = Data(bytes: spec, count: strlen(spec))
        return autoreleasepool {
          do {
            let film = try FilmWriter(URL(fileURLWithPath: String(cString: path)), JSONDecoder().decode(FilmSpec.self, from: data))
            return Unmanaged.passRetained(film).toOpaque()
          } catch {
            NSLog("yfcm: no film: %@", "\(error)" as NSString)
            return nil
          }
        }
      },
      frame: { film, time, y, yLine, c, cLine in
        guard let film, let y, let c else { return -1 }
        let writer = Unmanaged<FilmWriter>.fromOpaque(film).takeUnretainedValue()
        return autoreleasepool { writer.frame(time, y, Int(yLine), c, Int(cLine)) }
      },
      sound: { film, samples, count in
        guard let film, let samples else { return -1 }
        let writer = Unmanaged<FilmWriter>.fromOpaque(film).takeUnretainedValue()
        return autoreleasepool { writer.sound(samples, Int(count)) }
      },
      end: { film, seconds in
        guard let film else { return -1 }
        return Unmanaged<FilmWriter>.fromOpaque(film).takeRetainedValue().end(seconds)
      })
    // Rust keeps a copy of the text.
    kinds.withCString { text in
      films.kinds = text
      yfcm_set_films(&films)
    }
  }

  /// What this device can pack, the one that everybody can read first.
  static let kinds: String = {
    var list: CFArray?
    VTCopyVideoEncoderList(nil, &list)
    let all = (list as? [[String: Any]] ?? []).compactMap { ($0[kVTVideoEncoderList_CodecType as String] as? NSNumber)?.uint32Value }
    var out = ["avc"]
    if all.contains(kCMVideoCodecType_HEVC) { out += ["hevc", "hevc10"] }
    if all.contains(kCMVideoCodecType_AppleProRes422) { out.append("prores") }
    return out.joined(separator: ",")
  }()
}

/// What Rust says about a film (`rust/film/src/spec.rs`).
struct FilmSpec: Decodable {
  struct Sound: Decodable {
    let rate: Int
    let channels: Int
  }
  struct Live: Decodable {
    let id: String
    let still: Double
  }
  let wide: Int
  let high: Int
  let fps: Double
  let kind: String
  let mbit: Double
  let sound: Sound?
  let quarters: Int
  let taken: String
  let place: [Double]?
  let camera: String
  let live: Live?
  let timecode: UInt32?
}

/// One film. Used from one thread at a time.
final class FilmWriter {
  enum Failed: Error { case settings, start(Error?) }

  private let writer: AVAssetWriter
  private let pictures: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private var ears: AVAssetWriterInput?
  private var heard: Int64 = 0
  private var format: CMAudioFormatDescription?
  private let spec: FilmSpec
  private var frames = 0
  private static let scale: CMTimeScale = 90_000

  init(_ url: URL, _ spec: FilmSpec) throws {
    self.spec = spec
    if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    // The file is a film at each of these moments, also when the app is gone the next.
    writer.movieFragmentInterval = CMTime(value: 1, timescale: 1)

    let settings = Self.settings(spec)
    // Settings that do not go together would end the app further below.
    guard writer.canApply(outputSettings: settings, forMediaType: .video) else { throw Failed.settings }
    pictures = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    pictures.expectsMediaDataInRealTime = true
    pictures.transform = CGAffineTransform(rotationAngle: CGFloat(spec.quarters) * .pi / 2)
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: pictures,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: spec.kind == "hevc10"
          ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        kCVPixelBufferWidthKey as String: spec.wide,
        kCVPixelBufferHeightKey as String: spec.high,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
      ])
    writer.add(pictures)
    addSound()
    let marks = [stillMark(), clock()].compactMap { $0 }
    writer.metadata = said()
    guard writer.startWriting() else { throw Failed.start(writer.error) }
    writer.startSession(atSourceTime: .zero)
    // These have one entry each. Without their end the writer would wait for more of them.
    for mark in marks { mark() }
  }

  private static func settings(_ spec: FilmSpec) -> [String: Any] {
    var out: [String: Any] = [
      AVVideoWidthKey: spec.wide,
      AVVideoHeightKey: spec.high,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
    ]
    if spec.kind == "prores" {
      out[AVVideoCodecKey] = AVVideoCodecType.proRes422
      return out
    }
    var packing: [String: Any] = [
      AVVideoAverageBitRateKey: Int(spec.mbit * 1_000_000),
      AVVideoExpectedSourceFrameRateKey: max(1, Int(spec.fps.rounded(.up))),
      AVVideoMaxKeyFrameIntervalDurationKey: 1,
      AVVideoAllowFrameReorderingKey: false,
    ]
    switch spec.kind {
    case "hevc": out[AVVideoCodecKey] = AVVideoCodecType.hevc
    case "hevc10":
      out[AVVideoCodecKey] = AVVideoCodecType.hevc
      packing[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String
    default:
      out[AVVideoCodecKey] = AVVideoCodecType.h264
      packing[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
    }
    out[AVVideoCompressionPropertiesKey] = packing
    return out
  }

  private func addSound() {
    guard let s = spec.sound, s.rate > 0, s.channels > 0 else { return }
    let settings: [String: Any] = [
      AVFormatIDKey: kAudioFormatMPEG4AAC,
      AVSampleRateKey: s.rate,
      AVNumberOfChannelsKey: s.channels,
      AVEncoderBitRateKey: 96_000 * s.channels,
    ]
    guard writer.canApply(outputSettings: settings, forMediaType: .audio) else { return }
    let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
    input.expectsMediaDataInRealTime = true
    let each = UInt32(4 * s.channels)
    var kind = AudioStreamBasicDescription(
      mSampleRate: Double(s.rate), mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
      mBytesPerPacket: each, mFramesPerPacket: 1, mBytesPerFrame: each, mChannelsPerFrame: UInt32(s.channels), mBitsPerChannel: 32,
      mReserved: 0)
    CMAudioFormatDescriptionCreate(
      allocator: nil, asbd: &kind, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
      formatDescriptionOut: &format)
    guard format != nil, writer.canAdd(input) else { return }
    writer.add(input)
    ears = input
  }

  // MARK: what the film says about itself

  private static func item(_ key: String, _ value: String) -> AVMetadataItem {
    let out = AVMutableMetadataItem()
    out.keySpace = .quickTimeMetadata
    out.key = key as NSString
    out.value = value as NSString
    out.dataType = "com.apple.metadata.datatype.UTF-8"
    return out
  }

  private func said() -> [AVMetadataItem] {
    var out = [Self.item("com.apple.quicktime.software", "yfcm")]
    if !spec.camera.isEmpty { out.append(Self.item("com.apple.quicktime.model", spec.camera)) }
    if !spec.taken.isEmpty { out.append(Self.item("com.apple.quicktime.creationdate", spec.taken)) }
    if let p = spec.place, p.count == 2 {
      out.append(Self.item("com.apple.quicktime.location.ISO6709", String(format: "%+08.4f%+09.4f/", p[0], p[1])))
    }
    if let live = spec.live { out.append(Self.item("com.apple.quicktime.content.identifier", live.id)) }
    return out
  }

  /// Says which moment of a live photo is the photo. What comes back writes it.
  private func stillMark() -> (() -> Void)? {
    guard let live = spec.live else { return nil }
    let kind: [String: Any] = [
      kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
      kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String,
    ]
    var format: CMFormatDescription?
    CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
      allocator: nil, metadataType: kCMMetadataFormatType_Boxed, metadataSpecifications: [kind] as CFArray, formatDescriptionOut: &format)
    guard let format else { return nil }
    let input = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: format)
    let marks = AVAssetWriterInputMetadataAdaptor(assetWriterInput: input)
    guard writer.canAdd(input) else { return nil }
    writer.add(input)
    return {
      let item = AVMutableMetadataItem()
      item.keySpace = .quickTimeMetadata
      item.key = "com.apple.quicktime.still-image-time" as NSString
      item.value = 0 as NSNumber
      item.dataType = kCMMetadataBaseDataType_SInt8 as String
      let at = CMTime(seconds: live.still, preferredTimescale: Self.scale)
      marks.append(AVTimedMetadataGroup(items: [item], timeRange: CMTimeRange(start: at, duration: CMTime(value: 1, timescale: Self.scale))))
      input.markAsFinished()
    }
  }

  /// The time code of the first picture. What comes back writes it.
  private func clock() -> (() -> Void)? {
    guard let first = spec.timecode else { return nil }
    let fps = max(1, Int32(spec.fps.rounded()))
    var format: CMTimeCodeFormatDescription?
    CMTimeCodeFormatDescriptionCreate(
      allocator: nil, timeCodeFormatType: kCMTimeCodeFormatType_TimeCode32, frameDuration: CMTime(value: 1, timescale: fps),
      frameQuanta: UInt32(fps), flags: kCMTimeCodeFlag_24HourMax, extensions: nil, formatDescriptionOut: &format)
    guard let format else { return nil }
    let input = AVAssetWriterInput(mediaType: .timecode, outputSettings: nil, sourceFormatHint: format)
    guard writer.canAdd(input) else { return nil }
    writer.add(input)
    let way = AVAssetTrack.AssociationType.timecode.rawValue
    if pictures.canAddTrackAssociation(withTrackOf: input, type: way) { pictures.addTrackAssociation(withTrackOf: input, type: way) }
    return {
      var number = first.bigEndian
      guard let block = Self.block(&number, 4) else { return }
      // It holds until the end, which is not known yet. The end of the session cuts it.
      var timing = CMSampleTimingInfo(
        duration: CMTime(value: 86_400, timescale: 1), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
      var size = 4
      var sample: CMSampleBuffer?
      CMSampleBufferCreateReady(
        allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1, sampleTimingEntryCount: 1,
        sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample)
      if let sample { input.append(sample) }
      input.markAsFinished()
    }
  }

  private static func block(_ from: UnsafeRawPointer, _ bytes: Int) -> CMBlockBuffer? {
    var out: CMBlockBuffer?
    guard
      CMBlockBufferCreateWithMemoryBlock(
        allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
        dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &out) == kCMBlockBufferNoErr, let block = out,
      CMBlockBufferReplaceDataBytes(with: from, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) == kCMBlockBufferNoErr
    else { return nil }
    return block
  }

  // MARK: pictures and sound

  /// 1 when good, -2 for a full disk, -1 for all else.
  private var state: Int32 {
    if writer.status == .writing { return 1 }
    guard let e = writer.error as NSError? else { return -1 }
    let under = e.userInfo[NSUnderlyingErrorKey] as? NSError
    let full = [e, under].contains { x in
      guard let x else { return false }
      return (x.domain == AVFoundationErrorDomain && x.code == AVError.Code.diskFull.rawValue)
        || (x.domain == NSPOSIXErrorDomain && x.code == Int(ENOSPC))
        || (x.domain == NSCocoaErrorDomain && x.code == NSFileWriteOutOfSpaceError)
    }
    return full ? -2 : -1
  }

  /// The codec takes some time now and then. Three seconds are more than it ever should.
  private func ready(_ input: AVAssetWriterInput) -> Bool {
    for _ in 0..<3000 {
      if input.isReadyForMoreMediaData { return true }
      if writer.status != .writing { return false }
      usleep(1000)
    }
    return false
  }

  /// Adds a buffer of the camera as it is, for films that must keep all of its bits.
  func append(_ buffer: CVPixelBuffer, at time: Double) -> Int32 {
    guard ready(pictures), adaptor.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: Self.scale)) else {
      return min(state, -1)
    }
    frames += 1
    return 1
  }

  func frame(_ time: Double, _ y: UnsafePointer<UInt8>, _ yLine: Int, _ c: UnsafePointer<UInt8>, _ cLine: Int) -> Int32 {
    guard ready(pictures) else { return min(state, -1) }
    var out: CVPixelBuffer?
    if spec.kind == "hevc10" {
      // The places of the pool have 10 bits, and these pictures have 8. The codec changes them.
      CVPixelBufferCreate(
        nil, spec.wide, spec.high, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &out)
    } else if let pool = adaptor.pixelBufferPool {
      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
    }
    guard let buffer = out, CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return -1 }
    for (plane, from, line, row) in [(0, y, yLine, spec.wide), (1, c, cLine, (spec.wide + 1) / 2 * 2)] {
      guard let to = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { continue }
      let step = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
      for i in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) { memcpy(to + i * step, from + i * line, row) }
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    let names: [(CFString, CFString)] = [
      (kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2),
      (kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2),
      (kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2),
    ]
    for (key, value) in names { CVBufferSetAttachment(buffer, key, value, .shouldPropagate) }
    return append(buffer, at: time)
  }

  func sound(_ samples: UnsafePointer<Float>, _ count: Int) -> Int32 {
    guard let ears, let format, let s = spec.sound else { return 1 }
    let moments = count / s.channels
    guard moments > 0 else { return 1 }
    guard ready(ears), let block = Self.block(samples, moments * s.channels * 4) else { return min(state, -1) }
    var sample: CMSampleBuffer?
    CMAudioSampleBufferCreateReadyWithPacketDescriptions(
      allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: moments,
      presentationTimeStamp: CMTime(value: heard, timescale: CMTimeScale(s.rate)), packetDescriptions: nil, sampleBufferOut: &sample)
    guard let sample, ears.append(sample) else { return min(state, -1) }
    heard += Int64(moments)
    return 1
  }

  func end(_ seconds: Double) -> Int32 {
    guard writer.status == .writing else { return state }
    guard frames > 0 else {
      writer.cancelWriting()
      return 1
    }
    pictures.markAsFinished()
    ears?.markAsFinished()
    writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: Self.scale))
    let done = DispatchSemaphore(value: 0)
    writer.finishWriting { done.signal() }
    done.wait()
    return writer.status == .completed ? 1 : min(state, -1)
  }
}
