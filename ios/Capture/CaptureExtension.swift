import LockedCameraCapture
import SwiftUI

/// The camera of the Lock Screen: a live picture with the colours of the camera used last, and a shutter. The photos go to the
/// app, which develops them with everything that belongs to that camera. Nothing older than this session is shown here.
@main
struct YfcmCaptureExtension: LockedCameraCaptureExtension {
  var body: some LockedCameraCaptureExtensionScene {
    LockedCameraCaptureUIScene { session in LockedView(session: session) }
  }
}

struct LockedView: View {
  let session: LockedCameraCaptureSession
  @StateObject private var camera = LockedCamera()

  var body: some View {
    VStack(spacing: 0) {
      Text(camera.name)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.white.opacity(0.85))
        .frame(height: 44)
      LivePicture(camera: camera)
        .aspectRatio(3 / 4, contentMode: .fit)
        .overlay { if let said = camera.said { Text(said).foregroundStyle(.white).multilineTextAlignment(.center).padding(32) } }
        .overlay(alignment: .bottom) { if camera.zooms.count > 1 { lenses } }
        .overlay { Color.black.opacity(camera.blink ? 0.7 : 0).allowsHitTesting(false) }
      Spacer(minLength: 0)
      HStack {
        Button(action: open) {
          Group {
            if let last = camera.last {
              Image(uiImage: last).resizable().scaledToFill()
            } else {
              Image(systemName: "photo.on.rectangle").foregroundStyle(.white)
            }
          }
          .frame(width: 48, height: 48)
          .background(.white.opacity(0.14))
          .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel("Open yfcm")
        Spacer()
        Button(action: camera.shoot) {
          ZStack {
            Circle().strokeBorder(.white, lineWidth: 4)
            Circle().fill(.white).padding(8)
          }
          .frame(width: 76, height: 76)
        }
        .buttonStyle(Press())
        .accessibilityLabel("Take a photo")
        Spacer()
        Button(action: camera.turn) {
          Image(systemName: "arrow.triangle.2.circlepath")
            .font(.system(size: 20, weight: .medium))
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background(.white.opacity(0.14), in: Circle())
        }
        .accessibilityLabel("Turn around")
      }
      .padding(.horizontal, 28)
      .padding(.bottom, 24)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.black)
    .task { await camera.start(session.sessionContentURL) }
    .onDisappear { camera.stop() }
  }

  private var lenses: some View {
    HStack(spacing: 4) {
      ForEach(camera.zooms, id: \.self) { z in
        Button {
          camera.zoom(to: z)
        } label: {
          Text(z < 1 ? ".5" : String(format: "%g", z))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(camera.zoomed == z ? .yellow : .white)
            .frame(width: 44, height: 44)
        }
        .accessibilityLabel("Zoom \(String(format: "%g", z)) times")
      }
    }
    .background(.black.opacity(0.35), in: Capsule())
    .padding(.bottom, 10)
  }

  /// The system asks for the face or the code first. After that the photos of this session are in the roll.
  private func open() {
    Task {
      do {
        try await session.openApplication(for: NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture))
      } catch {
        // The person changed their mind, or the phone stays locked. The camera goes on.
      }
    }
  }
}

private struct Press: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.94 : 1)
      .animation(.spring(response: 0.45, dampingFraction: 0.75), value: configuration.isPressed)
  }
}
