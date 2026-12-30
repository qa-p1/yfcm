import 'dart:collection';
import 'dart:developer' as dev;

/// The last lines of what happened, for the hidden page and for a person who wants to report a fault. They stay on the device.
final class Log {
  Log._();
  static final _lines = ListQueue<String>();
  static const _most = 400;

  static void say(String what, [Object? why]) {
    final line = '${DateTime.now().toIso8601String().substring(11, 23)} $what${why == null ? '' : ': $why'}';
    _lines.addLast(line);
    if (_lines.length > _most) _lines.removeFirst();
    dev.log(line, name: 'yfcm');
  }

  static List<String> get lines => List.unmodifiable(_lines);
}
