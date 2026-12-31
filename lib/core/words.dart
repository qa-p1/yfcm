import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'log.dart';
import 'settings.dart';

/// The language that the person chose, by its short name. Empty follows the system.
const languageSetting = Setting('language', '');

/// The languages that yfcm may speak, each by its own name. One is offered when `assets/words` has its file.
const languages = <String, String>{
  'en': 'English',
  'hi': 'हिन्दी',
  'bn': 'বাংলা',
  'mr': 'मराठी',
  'te': 'తెలుగు',
  'ta': 'தமிழ்',
  'gu': 'ગુજરાતી',
  'ur': 'اردو',
  'kn': 'ಕನ್ನಡ',
  'ml': 'മലയാളം',
  'pa': 'ਪੰਜਾਬੀ',
  'or': 'ଓଡ଼ିଆ',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'pt': 'Português',
  'it': 'Italiano',
  'ru': 'Русский',
  'ar': 'العربية',
  'id': 'Bahasa Indonesia',
  'tr': 'Türkçe',
  'ja': '日本語',
  'ko': '한국어',
  'zh': '中文',
};

/// All words of one language. English stands in the code and is the key, so a word costs one look into a map, and a word
/// that nobody translated yet is still there in English.
@immutable
class Words {
  const Words._(this.language, this._said);

  static const english = Words._('en', {});

  /// The language on the screen.
  static Words now = english;

  final String language;

  /// A text for a text, or its forms for a number: `one`, `two`, `few`, `many`, `other`.
  final Map<String, Object?> _said;

  /// Written from right to left.
  bool get leftwards => const {'ar', 'ur', 'fa', 'he'}.contains(language);

  String say(String english) => switch (_said[english]) {
    final String s when s.isNotEmpty => s,
    _ => english,
  };

  String several(int n, String one, String other) {
    final forms = _said[other];
    String? form(String name) => forms is Map<String, Object?> ? forms[name] as String? : null;
    return Intl.pluralLogic(
      n,
      zero: form('zero'),
      one: form('one') ?? (forms == null ? one : null),
      two: form('two'),
      few: form('few'),
      many: form('many'),
      other: form('other') ?? other,
      locale: language,
      // In some languages the form for one is also the one for 21, so the number decides by its rule alone.
      useExplicitNumberCases: false,
    );
  }

  static Future<Words> read(String language, {AssetBundle? from}) async {
    if (language == 'en') return english;
    try {
      final text = await (from ?? rootBundle).loadString('assets/words/$language.json');
      return Words._(language, jsonDecode(text) as Map<String, Object?>);
    } on Object catch (e) {
      Log.say('words', e);
      return english;
    }
  }

  /// What has a file.
  static Future<Set<String>> here() async {
    try {
      final all = await AssetManifest.loadFromAssetBundle(rootBundle);
      final files = all.listAssets().where((a) => a.startsWith('assets/words/')).toSet();
      return {
        'en',
        for (final l in languages.keys)
          if (files.contains('assets/words/$l.json')) l,
      };
    } on Object catch (e) {
      Log.say('words', e);
      return {'en'};
    }
  }

  /// The language to speak: the one that was chosen, or the first of the system that is there, or English.
  static String choose(String said, List<Locale> system, Set<String> have) {
    if (have.contains(said)) return said;
    for (final l in system) {
      if (have.contains(l.languageCode)) return l.languageCode;
    }
    return 'en';
  }
}

extension Said on String {
  /// This English text in the language of the screen.
  String get t => Words.now.say(this);

  /// The same with something in the places in braces: `'{name} is new.'.fill({'name': 'Ruby'})`.
  String fill(Map<String, Object?> places) => _fill(t, places);
}

String _fill(String text, Map<String, Object?> places) => text.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
  final v = places[m[1]];
  return v == null ? m[0]! : (v is num ? numberSaid(v) : '$v');
});

/// A text with a number in it, `{n}`. The one for many is its key in the files.
String several(int n, String one, String other, {Map<String, Object?> places = const {}}) =>
    _fill(Words.now.several(n, one, other), {'n': n, ...places});

/// Where a language has no data yet, as in a test, English does.
String _by(String Function(String language) say) {
  try {
    return say(Words.now.language);
  } on Object {
    return say('en_US');
  }
}

String numberSaid(num v) => _by((l) => NumberFormat.decimalPattern(l).format(v));

/// 31 December 2026, in the order of the language.
String daySaid(DateTime t) => _by((l) => DateFormat.yMMMMd(l).format(t));

/// A quarter past eight, with 12 or 24 hours as the language has it.
String hourSaid(DateTime t) => _by((l) => DateFormat.jm(l).format(t));

/// The languages that are offered. Null before anybody looked.
final languagesProvider = FutureProvider<Set<String>>((ref) => Words.here());

/// Builds everything again and keeps all state, also what is constant. For another language, which is rare.
void rebuildAll(Element from) {
  from
    ..markNeedsBuild()
    ..visitChildren(rebuildAll);
}

/// What a file of words must not have. Empty when it is right. For the tests and `tool/words.dart`.
List<String> wrongIn(Map<String, Object?> file) {
  Set<String?> places(String s) => {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m[1]};
  const forms = {'zero', 'one', 'two', 'few', 'many', 'other'};
  final out = <String>[];
  for (final MapEntry(:key, :value) in file.entries) {
    switch (value) {
      case final String s:
        if (s.trim().isEmpty) out.add('"$key" is empty');
        if (!setEquals(places(s), places(key))) out.add('"$key" has other places');
      case final Map<String, Object?> m:
        if (m['other'] is! String || !forms.containsAll(m.keys)) out.add('"$key" has other forms');
        if (m['other'] case final String s when !setEquals(places(s), places(key))) out.add('"$key" has other places');
      default:
        out.add('"$key" is no text');
    }
  }
  return out;
}
