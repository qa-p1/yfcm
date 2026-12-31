import SwiftUI
import WidgetKit

// Two widgets with a photo: the last one, and one of this day in another year.

struct PhotoEntry: TimelineEntry {
  var date: Date
  var photo: Glance.Photo?
  var glance: Glance
}

struct PhotoView: View {
  let entry: PhotoEntry
  let empty: String

  var body: some View {
    Group {
      if let photo = entry.photo, let image = Glance.open(photo.file) {
        Color.clear
          .overlay(Image(uiImage: image).filled)
          .clipped()
          .overlay(alignment: .bottomLeading) {
            if !photo.words.isEmpty {
              Text(photo.words)
                .font(.footnote.weight(.semibold))
                .foregroundColor(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
            }
          }
          .accessibilityElement()
          .accessibilityLabel(Text(photo.words.isEmpty ? "The last photo" : photo.words))
          .widgetURL(Shared.link("roll", photo.id))
      } else {
        VStack(alignment: .leading, spacing: 10) {
          Lens().frame(width: 40, height: 40)
          Spacer(minLength: 0)
          Text(empty).font(.footnote).foregroundColor(Lamp.soft).minimumScaleFactor(0.8)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .widgetURL(Shared.link("roll"))
      }
    }
    .ground(Lamp.ground)
  }
}

/// The lens of the icon: three rings and the small red lamp.
struct Lens: View {
  var body: some View {
    GeometryReader { g in
      let s = min(g.size.width, g.size.height)
      ZStack {
        Circle().strokeBorder(Lamp.ink, lineWidth: s * 0.07)
        Circle().strokeBorder(Lamp.soft, lineWidth: s * 0.05).padding(s * 0.17)
        Circle().fill(Lamp.ring).padding(s * 0.3)
        Circle().fill(Lamp.glow).frame(width: s * 0.13, height: s * 0.13).offset(x: s * 0.09, y: -s * 0.09)
      }
    }
    .accessibilityHidden(true)
  }
}

struct LastPhotoProvider: TimelineProvider {
  func placeholder(in context: Context) -> PhotoEntry { PhotoEntry(date: Date(), photo: nil, glance: Glance()) }

  private func now() -> PhotoEntry {
    let g = Glance.read()
    return PhotoEntry(date: Date(), photo: g.last, glance: g)
  }

  func getSnapshot(in context: Context, completion: @escaping (PhotoEntry) -> Void) { completion(now()) }

  /// The app says when there is another one.
  func getTimeline(in context: Context, completion: @escaping (Timeline<PhotoEntry>) -> Void) {
    completion(Timeline(entries: [now()], policy: .never))
  }
}

struct LastPhotoWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "last", provider: LastPhotoProvider()) { entry in
      PhotoView(entry: entry, empty: entry.glance.nothing)
    }
    .configurationDisplayName("Last photo")
    .description("The photo that you took last.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    .contentMarginsDisabled()
  }
}

struct MemoryProvider: TimelineProvider {
  func placeholder(in context: Context) -> PhotoEntry { PhotoEntry(date: Date(), photo: nil, glance: Glance()) }

  func getSnapshot(in context: Context, completion: @escaping (PhotoEntry) -> Void) {
    let g = Glance.read()
    completion(PhotoEntry(date: Date(), photo: g.memories[Glance.day(Date())], glance: g))
  }

  /// One for each day that the app thought ahead. After that the widget has nothing to say until the app was open again.
  func getTimeline(in context: Context, completion: @escaping (Timeline<PhotoEntry>) -> Void) {
    let g = Glance.read()
    let today = Calendar.current.startOfDay(for: Date())
    let days = (0..<14).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    var entries = days.map { PhotoEntry(date: $0, photo: g.memories[Glance.day($0)], glance: g) }
    if let end = Calendar.current.date(byAdding: .day, value: 14, to: today) {
      entries.append(PhotoEntry(date: end, photo: nil, glance: g))
    }
    completion(Timeline(entries: entries, policy: .never))
  }
}

struct MemoryWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "memory", provider: MemoryProvider()) { entry in
      PhotoView(
        entry: entry,
        empty: entry.glance.shared ? entry.glance.say("quiet", "No photo of this day yet.") : entry.glance.nothing)
    }
    .configurationDisplayName("A memory")
    .description("A photo of this day in another year.")
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    .contentMarginsDisabled()
  }
}
