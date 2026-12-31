import SwiftUI

struct FinderView: View {
  @ObservedObject var phone: Phone
  @State private var chooses = false
  @State private var turned = 0.0

  private var ready: Bool { phone.there && phone.runs && phone.picture != nil }

  var body: some View {
    ZStack {
      Color.black
      if ready, let picture = phone.picture {
        Image(uiImage: picture).resizable().scaledToFit().accessibilityLabel("What the iPhone sees")
      }
      if !ready { waiting }
      if phone.countdown > 0 {
        Text("\(phone.countdown)")
          .font(.system(size: 72, weight: .semibold, design: .rounded))
          .monospacedDigit()
          .shadow(radius: 6)
          .contentTransition(.numericText(countsDown: true))
          .animation(.default, value: phone.countdown)
      }
      if ready { buttons }
    }
    .ignoresSafeArea()
    .focusable()
    // The crown goes from one end of the zoom to the other, and every doubling takes the same way.
    .digitalCrownRotation(
      $turned, from: 0, through: 1, by: 0.01, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true
    )
    .onChange(of: turned) { _, now in
      phone.zoom(to: phone.least * pow(phone.most / max(phone.least, 0.01), now))
    }
    .onChange(of: phone.there) { _, there in
      if there, phone.most > phone.least { turned = log(phone.zoom / phone.least) / log(phone.most / phone.least) }
    }
    .sheet(isPresented: $chooses) { list }
  }

  private var waiting: some View {
    VStack(spacing: 8) {
      Image(systemName: "iphone.gen3").font(.title2).foregroundStyle(.secondary)
      Text(phone.trouble ?? "Open yfcm on your iPhone.").font(.footnote).multilineTextAlignment(.center)
    }
    .padding(.horizontal, 20)
  }

  private var buttons: some View {
    VStack {
      Spacer()
      HStack(alignment: .center) {
        Button {
          phone.nextTimer()
        } label: {
          Group {
            if phone.timer > 0 { Text("\(phone.timer)").font(.body.weight(.semibold)) } else { Image(systemName: "timer") }
          }
          .frame(width: 44, height: 44)
          .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(phone.timer > 0 ? "Timer, \(phone.timer) seconds" : "Timer, off")
        Spacer()
        Button(action: phone.shoot) {
          ZStack {
            Circle().strokeBorder(.white, lineWidth: 3)
            Circle().fill(.white).padding(6)
          }
          .frame(width: 58, height: 58)
        }
        .accessibilityLabel("Take a photo")
        .handGestureShortcut11()
        Spacer()
        Button {
          chooses = true
        } label: {
          Image(systemName: "camera.aperture").frame(width: 44, height: 44).background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel("Cameras. Now \(phone.camera.name)")
      }
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 10)
    .padding(.bottom, 10)
  }

  private var list: some View {
    NavigationStack {
      List {
        if phone.canTurn {
          Button {
            phone.turn()
            chooses = false
          } label: {
            Label("Turn around", systemImage: "arrow.triangle.2.circlepath")
          }
        }
        ForEach(phone.cameras) { c in
          Button {
            phone.use(c)
            chooses = false
          } label: {
            HStack {
              Text(c.name)
              Spacer()
              if c.id == phone.camera.id { Image(systemName: "checkmark").foregroundStyle(.secondary) }
            }
          }
          .accessibilityAddTraits(c.id == phone.camera.id ? .isSelected : [])
        }
      }
      .navigationTitle("Cameras")
    }
  }
}

extension View {
  /// Two taps of thumb and finger press the shutter, since watchOS 11.
  @ViewBuilder func handGestureShortcut11() -> some View {
    if #available(watchOS 11.0, *) { handGestureShortcut(.primaryAction) } else { self }
  }
}
