import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings.dart';

// Each folder of features names its own settings here, and `main.dart` joins them. The page for settings lies in
// `lib/around` and knows nothing else.

/// Where a setting stands on the page, in this order.
enum SettingPart {
  shooting('Shooting'),
  look('Look'),
  film('Film'),
  photos('Photos'),
  games('For fun'),
  devices('Other devices'),
  app('App');

  const SettingPart(this.title);
  final String title;
}

/// One row on the page for settings: something to choose, or a page to open.
class SettingEntry {
  /// Something to choose from a few values. With `true` and `false` it is a switch.
  const SettingEntry.choice({
    required this.part,
    required this.name,
    required this.icon,
    required Setting<Object> this.setting,
    required this.choices,
    this.says,
    this.words = '',
    this.here,
  }) : open = null,
       also = const [];

  /// A page or a window. `also` are its settings, which go back to normal together with the others.
  const SettingEntry.page({
    required this.part,
    required this.name,
    required this.icon,
    required void Function(BuildContext context, WidgetRef ref) this.open,
    this.says,
    this.words = '',
    this.here,
    this.also = const [],
  }) : setting = null,
       choices = const {};

  final SettingPart part;
  final String name;

  /// What it does, in one short sentence. It is shown and searched.
  final String? says;

  /// Other words that a person may look for.
  final String words;
  final IconData icon;
  final Setting<Object>? setting;

  /// Values with their words.
  final Map<Object, String> choices;
  final void Function(BuildContext context, WidgetRef ref)? open;
  final List<Setting<Object>> also;

  /// Whether this device has it. What it cannot do is not on the page.
  final bool Function(WidgetRef ref)? here;

  bool get isSwitch => choices.length == 2 && choices.containsKey(true) && choices.containsKey(false);

  Object at(Map<String, Object?> settings) {
    final v = settings.pick(setting!);
    return choices.keys.firstWhere((k) => k == v, orElse: () => choices.keys.first);
  }
}

/// All rows. `main.dart` puts them in.
final settingEntriesProvider = Provider<List<SettingEntry>>((ref) => const []);

/// Settings without a row that still go back to normal, like what was chosen in the controls. What a person made, as own
/// cameras, groups and favourites, is never among them.
final quietSettingsProvider = Provider<List<Setting<Object>>>((ref) => const []);
