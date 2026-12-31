import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'bridge/api/export.dart' as rust;
import 'darkroom.dart';
import 'errors.dart';
import 'files/places.dart';
import 'recipe.dart';
import 'rust.dart';
import 'shots.dart';

/// Kinds of files that a photo can become.
enum ExportKind {
  jpeg('JPEG', 'jpg'),
  heif('HEIF', 'heic'),
  png('PNG', 'png'),
  tiff('TIFF, 16 bit', 'tif'),

  /// The RAW file itself, as the camera wrote it.
  dng('RAW original', 'dng');

  const ExportKind(this.label, this.ending);
  final String label;
  final String ending;
}

/// Before and after as one picture.
enum Pair { none, beside, under, half }

/// Everything that is asked when a photo is given away.
@immutable
class ExportWish {
  const ExportWish({
    this.kind = ExportKind.jpeg,
    this.longest = 0,
    this.quality = 95,
    this.wideColours = false,
    this.data = true,
    this.place = false,
    this.shape = 0,
    this.rim = 0,
    this.around = 'blur',
    this.pair = Pair.none,
  });
  final ExportKind kind;

  /// Longest side in pixels, 0 is all of them.
  final int longest;
  final int quality;

  /// Display P3 in place of sRGB.
  final bool wideColours;
  final bool data;
  final bool place;

  /// Width to height of a shape that the whole photo is put into. 0 is none.
  final double shape;
  final double rim;

  /// `blur` or a colour.
  final String around;
  final Pair pair;

  ExportWish copyWith({
    ExportKind? kind,
    int? longest,
    int? quality,
    bool? wideColours,
    bool? data,
    bool? place,
    double? shape,
    double? rim,
    String? around,
    Pair? pair,
  }) => ExportWish(
    kind: kind ?? this.kind,
    longest: longest ?? this.longest,
    quality: quality ?? this.quality,
    wideColours: wideColours ?? this.wideColours,
    data: data ?? this.data,
    place: place ?? this.place,
    shape: shape ?? this.shape,
    rim: rim ?? this.rim,
    around: around ?? this.around,
    pair: pair ?? this.pair,
  );
}

/// The system can write HEIF. Asked once.
final canHeifProvider = FutureProvider<bool>((ref) async {
  if (!Platform.isIOS && !Platform.isMacOS && !Platform.isAndroid) return false;
  try {
    return await const MethodChannel('yfcm/capture').invokeMethod<bool>('canHeif') ?? false;
  } on Object {
    return false;
  }
});

/// The RAW file of a shot, or null.
String? rawOf(Shot s) => s.rawPath ?? (p.extension(s.original).toLowerCase() == '.dng' ? s.originalPath : null);

/// Makes a file of a photo in the cache, ready to be shared or saved.
class Exporter {
  Exporter(this._ref);
  final Ref _ref;

  Future<File> make(Shot shot, Recipe recipe, ExportWish w, {Recipe? before}) async {
    final folder = Directory(p.join(_ref.read(placesProvider).cache.path, 'out'));
    await folder.create(recursive: true);
    final to = File(p.join(folder.path, 'yfcm-${shot.id}.${w.kind.ending}'));
    try {
      if (w.kind == ExportKind.dng) return await File(rawOf(shot)!).copy(to.path);
      await Rust.ready();
      // The system makes a HEIF out of a file that has lost nothing yet.
      final first = w.kind == ExportKind.heif ? File('${to.path}.png') : to;
      await rust.exportPhoto(
        d: developOf(shot, recipe, longest: w.longest),
        to: first.path,
        how: rust.ExportAs(
          kind: switch (w.kind) {
            ExportKind.jpeg => rust.FileKind.jpeg,
            ExportKind.png => rust.FileKind.png,
            ExportKind.tiff => rust.FileKind.tiff16,
            _ => rust.FileKind.png16,
          },
          quality: w.quality,
          wideColours: w.wideColours,
          data: w.data,
          place: w.place,
          shape: w.shape,
          rim: w.rim,
          around: w.around,
          before: w.pair == Pair.none ? null : before?.write(),
          across: w.pair != Pair.under,
          half: w.pair == Pair.half,
        ),
      );
      if (first.path != to.path) {
        final ok = await const MethodChannel('yfcm/capture')
            .invokeMethod<bool>('toHeif', {'from': first.path, 'to': to.path, 'quality': w.quality / 100});
        await first.delete();
        if (ok != true) throw YfTrouble(Trouble.saveFailed, 'no HEIF');
      }
      return to;
    } on YfTrouble {
      rethrow;
    } on Object catch (e) {
      throw YfTrouble(Trouble.saveFailed, e);
    }
  }
}

final exporterProvider = Provider<Exporter>(Exporter.new);
