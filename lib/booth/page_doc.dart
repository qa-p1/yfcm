import 'dart:convert';
import 'dart:ui' show Rect;

import '../core/look/extras.dart' show Part, PartWords;

export '../core/look/extras.dart' show Part, PartWords;

/// What a page is. Its editor shows other tools for each.
enum PageKind {
  strip('Strip'),
  collage('Collage'),
  story('Story'),
  contact('Contact sheet');

  const PageKind(this.word);
  final String word;
}

/// A page with several photos, as the engine reads it (`rust/core/src/page.rs`), and with `made`, which only this folder
/// knows: how its windows were laid out. It is never changed, only copied.
class PageDoc {
  const PageDoc(this.json);
  factory PageDoc.read(String text) => PageDoc(jsonDecode(text) as Part);

  final Part json;

  String write() => jsonEncode(json);

  Part get made => json.inner('made') ?? const {};
  PageKind get kind => PageKind.values.asNameMap()[made['kind']] ?? PageKind.collage;

  /// Width to height.
  double get ratio => json.number('ratio', 1);

  /// Height, when the width is 1.
  double get tall => 1 / ratio;
  int get seed => json.number('seed', 1).toInt();
  Part get ground => json.inner('ground') ?? const {};
  List<Part> _list(String key) => [...?(json[key] as List?)?.cast<Part>()];
  List<Part> get cells => _list('cells');
  List<Part> get films => _list('films');
  List<Part> get words => _list('words');
  List<Part> get stickers => _list('stickers');
  List<Part> get strokes => _list('strokes');

  /// Photos that found no window in this layout. They come back with a larger one.
  List<Part> get aside => [...?(made['aside'] as List?)?.cast<Part>()];

  /// Each photo is a print that lies where a finger put it.
  bool get free => made['free'] == true;

  /// Windows with a photo, and all windows.
  int get filled => cells.where(hasPhoto).length;

  /// Some of its photos are several pictures.
  bool get moves => kind != PageKind.contact && (plays || cells.any((c) => ((c['files'] as List?)?.length ?? 0) > 1));

  /// Films play on it. Paper cannot do that, so a contact sheet shows a picture of each.
  bool get plays => kind != PageKind.contact && cells.any((c) => c['film'] != null);

  PageDoc with_(String key, Object? value) => PageDoc(json.with_(key, value));
  PageDoc make(String key, Object? value) => with_('made', made.with_(key, value));
  PageDoc grounded(String key, Object? value) => with_('ground', ground.with_(key, value));

  PageDoc cell(int i, Part Function(Part) how) =>
      with_('cells', [for (final (n, c) in cells.indexed) n == i ? how(c) : c]);
}

/// A photo of the roll that is not in the folder of the page yet has a `shot`. Afterwards it has `files`.
bool hasPhoto(Part c) => c['shot'] != null || ((c['files'] as List?)?.isNotEmpty ?? false);

/// What belongs to the photo (`own` is its shape, `view` a smaller one for the screen) and goes with it from window to window. All else belongs to the window.
const photoWords = {'shot', 'files', 'film', 'recipe', 'view', 'own', 'zoom', 'shift'};

Part photoOf(Part cell) => {
  for (final e in cell.entries)
    if (photoWords.contains(e.key)) e.key: e.value,
};
Part windowOf(Part cell) => {
  for (final e in cell.entries)
    if (!photoWords.contains(e.key)) e.key: e.value,
};

/// Left, top, wide, high as parts of the page.
Rect placeOf(Part c) {
  final at = c['at'] as List?;
  double n(int i, double usual) => ((at?[i] as num?) ?? usual).toDouble();
  return Rect.fromLTWH(n(0, 0), n(1, 0), n(2, 1), n(3, 1));
}

/// Short numbers in the file.
double short(double v) => (v * 100000).round() / 100000;
List<double> shortRect(Rect r) => [short(r.left), short(r.top), short(r.width), short(r.height)];
(double, double) pairOf(Part p, String key, [(double, double) usual = (0, 0)]) {
  final v = p[key] as List?;
  return v == null || v.length < 2 ? usual : ((v[0] as num).toDouble(), (v[1] as num).toDouble());
}
