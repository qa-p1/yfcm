import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:flutter/widgets.dart' show IconData;
import 'package:yf_kit/yf_kit.dart' show Ph;

import 'bridge/api/depth.dart' as rust;
import 'files/places.dart';
import 'log.dart';
import 'look/extras.dart';
import 'modes.dart';
import 'recipe.dart';
import 'rust.dart';
import 'settings.dart';
import 'shooter.dart';
import 'shots.dart';

/// What the device knew of depth, as it wrote it, and the picture of depth that the engine reads: upright as the person saw
/// the photo, near is white. Both lie beside the original and never leave yfcm.
const depthRaw = 'depth-raw.png';

/// What the device knew, as it stays when a person corrects it.
const depthBase = 'depth-base.png';
const depthFile = 'depth.png';

/// The steps of a lens, from the widest to the smallest opening.
const apertures = [1.2, 1.4, 2.0, 2.8, 4.0, 5.6, 8.0, 11.0, 16.0];

String apertureName(double f) => 'f/${f < 10 && f != 2 && f != 4 && f != 8 ? f.toStringAsFixed(1) : f.round()}';

/// The words and pictures of the shapes of blur.
const blurWords = <String, (String word, IconData icon)>{
  'round': ('Round', Ph.circle),
  'six': ('Six blades', Ph.hexagon),
  'eight': ('Eight blades', Ph.octagon),
  'heart': ('Hearts', Ph.heart),
  'star': ('Stars', Ph.star),
  'cat': ('Cat eyes', Ph.eye),
  'swirl': ('Swirl', Ph.spiral),
};

/// How light looks when it is out of focus, by its word in the recipe.
const blurShapes = ['round', 'six', 'eight', 'heart', 'star', 'cat', 'swirl'];

/// What was chosen last for portraits.
const portraitF = Setting<num>('portraitF', 2);
const portraitShape = Setting('portraitShape', 'round');

/// `none`, `dark`, `grey`, or a colour as `#rrggbb`.
const portraitBehind = Setting('portraitBehind', 'none');

/// How large somebody is, for cameras that know nothing of depth: a word of [ovals].
const portraitSize = Setting('portraitSize', 'middle');

/// Half width and half height in parts of the picture.
const ovals = {'far': (0.13, 0.24), 'middle': (0.23, 0.36), 'near': (0.36, 0.50)};

/// The id of the mode that asks for depth.
const portraitId = 'portrait';

/// The part of a recipe for the ground behind somebody.
Part behindOf(String word) => switch (word) {
  'dark' => {'darker': 0.85},
  'grey' => {'grey': 1.0},
  final c when c.startsWith('#') => {'colour': c},
  _ => const {},
};

/// What the portrait mode puts on the next shot, or null when another one is on. The shutter asks for this and may not
/// wait for itself, so it is told and does not ask on.
class DeepWish extends Notifier<Part?> {
  @override
  Part? build() => null;

  /// A moment later, because whoever tells it may be in the middle of being built.
  void put(Part? to) => Future.microtask(() {
    if (ref.mounted && '$to' != '$state') state = to;
  });
}

final deepProvider = NotifierProvider<DeepWish, Part?>(DeepWish.new);

/// The same as it follows from what was chosen and tapped.
final portraitProvider = Provider<Part?>((ref) {
  if (ref.watch(modeProvider.select((m) => m.id)) != portraitId) return null;
  final s = ref.watch(settingsProvider);
  ref.watch(
    shooterProvider.select((s) => (s.at, s.ratio, s.capture.depth, s.capture.quarters, s.capture.wide, s.capture.cut)),
  );
  final now = ref.read(shooterProvider);
  final at = onNegative(now, now.at ?? (0.5, 0.46));
  return {
    'f': s.pick(portraitF),
    'x': _short(at.$1),
    'y': _short(at.$2),
    // Until somebody is tapped, the one who stands in front is sharp.
    if (now.at == null && now.capture.depth) 'auto': true,
    if (s.pick(portraitShape) != 'round') 'shape': s.pick(portraitShape),
    ...behindOf(s.pick(portraitBehind)),
    // Without a sensor somebody is an oval, until the photo is there and their edge can be looked for.
    if (!now.capture.depth) 'marks': {'oval': ovalAt(now, now.at ?? (0.5, 0.52), s.pick(portraitSize))},
  };
});

double _short(double v) => (v.clamp(0, 1) * 10000).round() / 10000;

/// From a place in the picture to one in the whole upright feed, as it is shown.
(double, double) onNegative(Shooting s, (double, double) at) {
  final (w, h) = partOfFeed(s);
  return (0.5 + (at.$1 - 0.5) * w, 0.5 + (at.$2 - 0.5) * h);
}

/// How much of the whole feed the picture shows, across and down.
(double, double) partOfFeed(Shooting s) {
  final c = s.capture;
  final feed = c.quarters.isOdd ? c.high / c.wide : c.wide / c.high;
  final (w, h) = s.ratio < feed ? (s.ratio / feed, 1.0) : (1.0, feed / s.ratio);
  return (w / max(1, c.cut), h / max(1, c.cut));
}

/// Somebody around a place of the picture, as an oval of the negative.
List<double> ovalAt(Shooting s, (double, double) at, String size) {
  final (a, b) = ovals[size] ?? ovals['middle']!;
  final (w, h) = partOfFeed(s);
  final (x, y) = onNegative(s, at);
  return [_short(x), _short(y), _short(a * w), _short(b * h)];
}

/// Tells the shutter what is wanted, as long as something listens to this.
final portraitOnProvider = Provider<void>((ref) {
  final wish = ref.read(deepProvider.notifier);
  ref
    ..listen(portraitProvider, (_, to) => wish.put(to), fireImmediately: true)
    ..onDispose(() => wish.put(null));
});

/// Tells the live picture where somebody stands, while the camera cannot. It works as long as something listens to it.
final sketchProvider = Provider<void>((ref) {
  final live = ref.watch(shooterProvider.select((s) => s.live));
  final marks = ref.watch(deepProvider.select((d) => d?['marks'] == null ? '' : jsonEncode(d!['marks'])));
  final own = ref.watch(shooterProvider.select((s) => s.capture.depth));
  if (live == null || own) return;
  Future<void> tell(String m) async {
    try {
      await rust.liveMarks(live: live.id, marks: m);
    } on Object catch (e) {
      Log.say('marks', e);
    }
  }

  tell(marks);
  ref.onDispose(() => tell(''));
});

extension Deep on Recipe {
  Part? get depth => rest['depth'] as Part?;

  Recipe withDepth(Part? d) => copyWith(
    rest: {
      for (final e in rest.entries)
        if (e.key != 'depth') e.key: e.value,
      'depth': ?d,
    },
  );

  /// For a shot in `folder`: the place where its picture of depth will be, turned as the device was held.
  Recipe deepIn(String folder, Places places, {int quarters = 0}) {
    final d = depth;
    if (d == null) return this;
    var x = (d['x'] as num?)?.toDouble() ?? 0.5, y = (d['y'] as num?)?.toDouble() ?? 0.5;
    final marks = d['marks'] as Map?;
    var oval = (marks?['oval'] as List?)?.map((v) => (v as num).toDouble()).toList();
    for (var i = 0; i < quarters % 4; i++) {
      (x, y) = (1 - y, x);
      if (oval != null) oval = [1 - oval[1], oval[0], oval[3], oval[2]];
    }
    return withDepth({
      ...d,
      'file': homeName(places, p.join(folder, depthFile)),
      'x': _short(x),
      'y': _short(y),
      if (oval != null) 'marks': {...marks!.cast<String, Object?>(), 'oval': oval.map(_short).toList()},
    });
  }
}

/// How a recipe names a file: from the folder of yfcm on, with `/`.
String homeName(Places places, String path) => p.posix.joinAll(p.split(p.relative(path, from: places.data.path)));

extension DeepShot on Shot {
  /// Something is known of how far away things are.
  bool get hasDepth => File(p.join(folder, depthFile)).existsSync();
}

/// The picture of depth of a shot is made from what the device wrote, or from the marks of the person, before the photo is
/// developed for the first time. When the app ends in between, it is made at the next start.
Future<void> readyDepth(Shot shot, Places places) async {
  final Recipe recipe;
  try {
    recipe = await shot.recipe();
  } on Object {
    // Whoever develops it says what is wrong.
    return;
  }
  final d = recipe.depth;
  final file = d?['file'];
  if (d == null || file is! String) return;
  final to = p.join(places.data.path, p.joinAll(p.posix.split(file)));
  if (File(to).existsSync() || !p.isWithin(shot.folder, to)) return;
  await Rust.ready();
  final raw = File(p.join(shot.folder, depthRaw));
  final mirror = recipe.rest['mirror'] == true;
  try {
    if (raw.existsSync()) {
      await rust.depthTurned(from: raw.path, to: to, quarters: 0, mirror: mirror);
      await File(to).copy(p.join(shot.folder, depthBase));
      await raw.delete();
      return;
    }
    await rust.depthByHand(
      photo: shot.originalPath,
      mirror: mirror,
      base: await _person(shot, mirror),
      marks: jsonEncode(
        d['marks'] ??
            {
              'oval': [d['x'] ?? 0.5, d['y'] ?? 0.5, 0.23, 0.32],
            },
      ),
      x: (d['x'] as num?)?.toDouble() ?? 0.5,
      y: (d['y'] as num?)?.toDouble() ?? 0.5,
      to: to,
    );
  } on Object catch (e) {
    // The photo is good without its blur.
    Log.say('depth', e);
  }
}

/// Some systems find people by themselves, on the device. Null where they do not, or when nobody is there.
Future<String?> _person(Shot shot, bool mirror) async {
  final found = await findPerson(shot, p.join(shot.folder, 'person.png'));
  if (found != null && mirror) await rust.depthTurned(from: found, to: found, quarters: 0, mirror: true);
  return found;
}

Future<String?> findPerson(Shot shot, String to) async {
  if (!Platform.isIOS && !Platform.isMacOS) return null;
  try {
    final ok = await const MethodChannel('yfcm/photos')
        .invokeMethod<bool>('findPerson', {'path': shot.originalPath, 'to': to});
    return ok == true && File(to).existsSync() ? to : null;
  } on Object catch (e) {
    Log.say('person', e);
    return null;
  }
}
