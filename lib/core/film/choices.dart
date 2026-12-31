import 'dart:math';

import 'package:flutter/foundation.dart';

import '../cameras.dart';
import '../look/extras.dart';
import '../recipe.dart';
import '../settings.dart';
import 'writer.dart';

/// The shorter side of a film in pixels.
const filmSize = Setting<num>('filmSize', 1080);

/// Pictures in a second. 0 is up to the camera in use.
const filmSpeed = Setting<num>('filmSpeed', 0);

/// One of [FilmKind].
const filmPack = Setting('filmPack', FilmKind.usual);

/// Millions of bits in a second. 0 is what suits the size.
const filmRate = Setting<num>('filmRate', 0);

/// `camera` is the sound of the camera in use, else a name of [voices]. `none` films without sound.
const filmVoice = Setting('filmVoice', 'camera');

/// The words of a recorder: `camera` where the camera has them, `saved`, `shown` only on the screen, or `off`.
const filmTape = Setting('filmTape', 'camera');

/// The film as the camera saw it is kept beside the one with the look, so that the look can be changed later.
const filmKeep = Setting('filmKeep', true);

/// A film with deep colours for grading gets a second one with the look. Without it the look is only on the screen.
const filmLookToo = Setting('filmLookToo', true);

/// `off`, `normal`, `strong`, or `hand` for a hand that shakes on purpose.
const filmSteady = Setting('filmSteady', 'normal');

/// How the brightness goes to the file: `plain`, or `log` where the device has it.
const filmTone = Setting('filmTone', 'plain');

/// Decibels on top of the microphone.
const filmGain = Setting<num>('filmGain', 0);
const filmWind = Setting('filmWind', false);

/// The microphone by its name in the system. Empty is the usual one.
const filmEar = Setting('filmEar', '');

/// The sound goes to the headset while it is filmed.
const filmListen = Setting('filmListen', false);

/// `none`, `clock`, `free` or `zero`.
const filmCode = Setting('filmCode', 'none');

/// When the free time code began, in milliseconds since 1970.
const filmCodeFrom = Setting<num>('filmCodeFrom', 0);

/// Seconds that a tap on a lens takes while it films. 0 is at once.
const glideSeconds = Setting<num>('glideSeconds', 0.6);

/// How much quicker a time lapse is shown than it was.
const lapseTimes = Setting<num>('lapseTimes', 10);

/// Seconds that each picture of a time lapse gathers light. 0 is as usual.
const lapseLong = Setting<num>('lapseLong', 0);

/// Each photo keeps a moment before and after it.
const liveSetting = Setting('live', false);

/// Seconds before the photo and after it.
const liveBefore = 1.5, liveAfter = 1.5;

/// Both sides at once: `off`, `small` in a corner, `half`, or `files` for two of each.
const bothWay = Setting('bothWay', 'off');

/// Seconds that are kept before the press. 0 is none.
const holdUp = Setting<num>('holdUp', 0);

/// How many times slower, shown at 30 pictures in a second.
const slowTimes = Setting<num>('slowTimes', 4);

/// Seconds that the lens takes from one mark to the other.
const pullSeconds = Setting<num>('pullSeconds', 2);

/// Pictures in a second of a film out of single pictures, and how much is seen of the last one, 0 to 1.
const stopSpeed = Setting<num>('stopSpeed', 12);
const stopSkin = Setting<num>('stopSkin', 0.4);

/// A text that runs under the lens, how large its letters are, and how it runs: words in a minute, or 0 by the voice.
const readText = Setting('readText', '');
const readOn = Setting('readOn', false);
const readSize = Setting<num>('readSize', 26);
const readPace = Setting<num>('readPace', 130);

/// What stands on the clapper.
const clapScene = Setting('clapScene', '1');
const clapTake = Setting<num>('clapTake', 1);

/// A folder on a disk that is connected, or empty.
const filmDisk = Setting('filmDisk', '');

/// The speeds that people know. A device offers those that it can.
const speeds = <int>[8, 12, 15, 18, 24, 25, 30, 48, 50, 60, 100, 120, 240];

/// The shorter sides, with the words for them.
const sizes = <int, String>{480: '480p', 720: '720p', 1080: '1080p', 1440: '1440p', 2160: '4K', 4320: '8K'};

/// The sounds that `rust/film/src/voice.rs` makes, with the words for them.
const voices = <String, String>{
  'clean': 'Clean',
  'thin': 'Thin',
  'hiss': 'Hiss',
  'one': 'One channel',
  'projector': 'Projector',
  'phone': 'Old phone',
  'slides': 'Slides',
  'none': 'No sound',
};

/// Pictures in a second with a camera. One that only shows slides films like any other.
double fpsOf(Camera? c, Map<String, Object?> settings) {
  final own = settings.pick(filmSpeed).toDouble();
  return own > 0 ? own : (c?.fps ?? 30);
}

String voiceOf(Camera? c, Map<String, Object?> settings) {
  final said = settings.pick(filmVoice);
  if (said != 'camera') return said;
  return (c?.reel['voice'] as String?) ?? 'clean';
}

/// Where the words of a recorder stand: `saved`, `shown` or `off`.
String tapeOf(Camera? c, Map<String, Object?> settings) {
  final said = settings.pick(filmTape);
  if (said != 'camera') return said;
  return c?.stamp == 'tape' ? 'saved' : 'off';
}

/// The size of a film in pixels as it is looked at. `ratio` is that of the picture on the screen, and with an odd `turned`
/// the device lies on its side.
@immutable
class FilmSize {
  const FilmSize(this.wide, this.high);
  factory FilmSize.of(double ratio, num short, {int turned = 0}) {
    int even(double v) => max(1, (v / 2).round()) * 2;
    final w = even(ratio < 1 ? short.toDouble() : short * ratio),
        h = even(ratio < 1 ? short / ratio : short.toDouble());
    return turned.isOdd ? FilmSize(h, w) : FilmSize(w, h);
  }
  final int wide;
  final int high;
  int get long => max(wide, high);

  @override
  bool operator ==(Object other) => other is FilmSize && other.wide == wide && other.high == high;
  @override
  int get hashCode => Object.hash(wide, high);
}

/// The recipe of a photo made into the one of a film: with what moves, and without paper. The words of a recorder are drawn
/// by the engine as they change, so they leave the look.
Recipe filmed(Recipe r, Camera c, Map<String, Object?> settings, {double fps = 0}) {
  final stamp = r.rest['stamp'] as Map<String, Object?>?, frame = r.rest['frame'] as Map<String, Object?>?;
  final hand = settings.pick(filmSteady) == 'hand';
  return r.copyWith(
    rest: {
      for (final e in r.rest.entries)
        if (!(e.key == Extra.stamp.name && stamp?['style'] == 'tape') &&
            !(e.key == Extra.frame.name && frame?['kind'] != 'gate'))
          e.key: e.value,
      'reel': {
        for (final e in c.reel.entries)
          if (e.key != 'voice') e.key: e.value,
        'fps': fps > 0 ? fps : fpsOf(c, settings),
        if (hand) 'hand': 0.6,
        'voice': voiceOf(c, settings) == 'none' ? 'clean' : voiceOf(c, settings),
      },
    },
  );
}

/// The number of the first picture for a time code, or null.
int? codeAt(DateTime now, double fps, Map<String, Object?> settings) {
  double day(DateTime t) => t.difference(DateTime(t.year, t.month, t.day)).inMilliseconds / 1000;
  return switch (settings.pick(filmCode)) {
    'clock' => (day(now) * fps).floor(),
    'free' => ((now.millisecondsSinceEpoch - settings.pick(filmCodeFrom)) / 1000 % 86400 * fps).floor(),
    'zero' => 0,
    _ => null,
  };
}

/// `10:20:30:12`, hours, minutes, seconds and pictures.
String codeWords(int picture, double fps) {
  final whole = max(1, fps.round());
  final s = picture ~/ whole;
  String two(int n) => '$n'.padLeft(2, '0');
  return [s ~/ 3600 % 24, s ~/ 60 % 60, s % 60, picture % whole].map(two).join(':');
}

/// `0:07`, `12:30`, `1:02:03`, as a recorder shows its time.
String clockWords(double seconds) {
  final s = max(0, seconds.floor());
  String two(int n) => '$n'.padLeft(2, '0');
  return s < 3600 ? '${s ~/ 60}:${two(s % 60)}' : '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}

/// `82 MB`, `1.4 GB`.
String bytesWords(double bytes) {
  final mb = bytes / 1e6;
  if (mb < 1000) return '${mb < 10 ? mb.toStringAsFixed(1) : mb.round()} MB';
  final gb = mb / 1000;
  return '${gb < 10 ? gb.toStringAsFixed(1) : gb.round()} GB';
}
