import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Where a key works.
enum KeyPlace {
  everywhere('Everywhere'),
  camera('Camera'),
  photo('One photo'),
  burst('Photos of one moment'),
  photos('All photos'),
  compare('Side by side'),
  batch('Many photos'),
  cut('Cutting a film');

  const KeyPlace(this.words);
  final String words;
}

/// Every key of yfcm. Pages bind them by their names here, and the page of keys shows this list, so nothing can be missing.
enum YfKey {
  help(KeyPlace.everywhere, 'Show all keys', [], character: '?'),
  open(KeyPlace.everywhere, 'Open photos', [LogicalKeyboardKey.keyO], command: true),
  openFolder(KeyPlace.everywhere, 'Open a folder', [LogicalKeyboardKey.keyO], command: true, shift: true),
  batch(KeyPlace.everywhere, 'Many photos at once', [LogicalKeyboardKey.keyB], command: true),
  settings(KeyPlace.everywhere, 'Settings', [LogicalKeyboardKey.comma], command: true),
  full(KeyPlace.everywhere, 'Whole screen', [LogicalKeyboardKey.f11]),

  shoot(KeyPlace.camera, 'Take a photo', [
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.enter,
    // A headset, and the small remotes that people buy for phones.
    LogicalKeyboardKey.mediaPlayPause,
    LogicalKeyboardKey.headsetHook,
    LogicalKeyboardKey.camera,
  ]),
  next(KeyPlace.camera, 'Next favourite', [LogicalKeyboardKey.arrowRight]),
  before(KeyPlace.camera, 'Favourite before', [LogicalKeyboardKey.arrowLeft]),
  favourite(KeyPlace.camera, 'One of the first nine favourites', digits, says: '1 to 9'),
  closer(KeyPlace.camera, 'Closer', [LogicalKeyboardKey.arrowUp]),
  farther(KeyPlace.camera, 'Farther', [LogicalKeyboardKey.arrowDown]),
  brighter(KeyPlace.camera, 'Brighter', [LogicalKeyboardKey.bracketRight]),
  darker(KeyPlace.camera, 'Darker', [LogicalKeyboardKey.bracketLeft]),
  usual(KeyPlace.camera, 'Zoom and light as at first', [LogicalKeyboardKey.digit0]),
  cameras(KeyPlace.camera, 'Cameras', [LogicalKeyboardKey.keyC]),
  controls(KeyPlace.camera, 'Controls', [LogicalKeyboardKey.keyS]),
  heartCamera(KeyPlace.camera, 'Heart for this camera', [LogicalKeyboardKey.keyH]),
  flash(KeyPlace.camera, 'Flash', [LogicalKeyboardKey.keyF]),
  timer(KeyPlace.camera, 'Timer', [LogicalKeyboardKey.keyT]),
  grid(KeyPlace.camera, 'Grid', [LogicalKeyboardKey.keyG]),
  shape(KeyPlace.camera, 'Shape of the picture', [LogicalKeyboardKey.keyA]),
  date(KeyPlace.camera, 'Date', [LogicalKeyboardKey.keyD]),
  frame(KeyPlace.camera, 'Frame', [LogicalKeyboardKey.keyR]),
  turn(KeyPlace.camera, 'Turn around, or the next webcam', [LogicalKeyboardKey.keyW]),
  luck(KeyPlace.camera, 'Any camera, by luck', [LogicalKeyboardKey.keyL]),
  bodyView(KeyPlace.camera, 'The back of the camera', [LogicalKeyboardKey.keyB]),
  allLooks(KeyPlace.camera, 'All looks at once', [LogicalKeyboardKey.keyK]),
  beside(KeyPlace.camera, 'Two cameras in one picture', [LogicalKeyboardKey.keyV]),
  bare(KeyPlace.camera, 'Without the look, while it is held', [LogicalKeyboardKey.keyX]),
  mode(KeyPlace.camera, 'Next way to shoot', [LogicalKeyboardKey.keyM]),
  modeBefore(KeyPlace.camera, 'Way to shoot before', [LogicalKeyboardKey.keyM], shift: true),
  byHand(KeyPlace.camera, 'Light, focus and white by hand', [LogicalKeyboardKey.keyI]),
  nextWheel(KeyPlace.camera, 'Next wheel', [LogicalKeyboardKey.keyN]),
  wheelUp(KeyPlace.camera, 'Turn the wheel up', [LogicalKeyboardKey.period]),
  wheelDown(KeyPlace.camera, 'Turn the wheel down', [LogicalKeyboardKey.comma]),
  chart(KeyPlace.camera, 'Histogram, colours, waveform', [LogicalKeyboardKey.keyY]),
  stripes(KeyPlace.camera, 'Stripes on lost white and black', [LogicalKeyboardKey.keyZ]),
  hold(KeyPlace.camera, 'Hold focus and light', [LogicalKeyboardKey.keyE]),
  roll(KeyPlace.camera, 'Last photo', [LogicalKeyboardKey.keyP]),
  leave(KeyPlace.camera, 'Close what is open', [LogicalKeyboardKey.escape]),

  nextPhoto(KeyPlace.photo, 'Next', [LogicalKeyboardKey.arrowRight]),
  photoBefore(KeyPlace.photo, 'Before', [LogicalKeyboardKey.arrowLeft]),
  play(KeyPlace.photo, 'Play a film or a live photo', [LogicalKeyboardKey.space]),
  heart(KeyPlace.photo, 'Heart', [LogicalKeyboardKey.keyH]),
  details(KeyPlace.photo, 'Details', [LogicalKeyboardKey.keyI]),
  edit(KeyPlace.photo, 'Edit', [LogicalKeyboardKey.keyE]),
  looks(KeyPlace.photo, 'All looks on this photo', [LogicalKeyboardKey.keyK]),
  share(KeyPlace.photo, 'Share', [LogicalKeyboardKey.keyS]),
  versions(KeyPlace.photo, 'Side by side with other cameras', [LogicalKeyboardKey.keyV]),
  delete(KeyPlace.photo, 'Into the bin', [LogicalKeyboardKey.delete, LogicalKeyboardKey.backspace]),
  all(KeyPlace.photo, 'All photos', [LogicalKeyboardKey.keyG]),
  back(KeyPlace.photo, 'Back', [LogicalKeyboardKey.escape]),

  nextOfBurst(KeyPlace.burst, 'Next', [LogicalKeyboardKey.arrowRight]),
  beforeOfBurst(KeyPlace.burst, 'Before', [LogicalKeyboardKey.arrowLeft]),
  chooseOfBurst(KeyPlace.burst, 'Choose, or not', [LogicalKeyboardKey.space]),
  keepOfBurst(KeyPlace.burst, 'Keep the chosen ones', [LogicalKeyboardKey.enter]),
  backFromBurst(KeyPlace.burst, 'Back', [LogicalKeyboardKey.escape]),

  chooseAll(KeyPlace.photos, 'Choose all', [LogicalKeyboardKey.keyA], command: true),
  deleteChosen(KeyPlace.photos, 'Chosen ones into the bin', [LogicalKeyboardKey.delete]),
  backFromAll(KeyPlace.photos, 'Back', [LogicalKeyboardKey.escape]),

  two(KeyPlace.compare, 'Two versions', [LogicalKeyboardKey.digit2]),
  four(KeyPlace.compare, 'Four versions', [LogicalKeyboardKey.digit4]),
  fit(KeyPlace.compare, 'The whole picture', [LogicalKeyboardKey.digit0]),
  backFromCompare(KeyPlace.compare, 'Back', [LogicalKeyboardKey.escape]),

  go(KeyPlace.batch, 'Start, pause, go on', [LogicalKeyboardKey.space]),
  backFromBatch(KeyPlace.batch, 'Back', [LogicalKeyboardKey.escape]),

  playFilm(KeyPlace.cut, 'Play, stand still', [LogicalKeyboardKey.space]),
  frameNext(KeyPlace.cut, 'Next picture', [LogicalKeyboardKey.arrowRight]),
  frameBefore(KeyPlace.cut, 'Picture before', [LogicalKeyboardKey.arrowLeft]),
  splitFilm(KeyPlace.cut, 'Split here', [LogicalKeyboardKey.keyS]),
  beginHere(KeyPlace.cut, 'The piece begins here', [LogicalKeyboardKey.keyI]),
  endHere(KeyPlace.cut, 'The piece ends here', [LogicalKeyboardKey.keyO]),
  pieceAway(KeyPlace.cut, 'Take the piece away', [LogicalKeyboardKey.delete, LogicalKeyboardKey.backspace]),
  filmPhoto(KeyPlace.cut, 'Photo of this picture', [LogicalKeyboardKey.keyP]),
  lineWider(KeyPlace.cut, 'Wider line', [LogicalKeyboardKey.equal]),
  lineNarrower(KeyPlace.cut, 'Narrower line', [LogicalKeyboardKey.minus]),
  backFromCut(KeyPlace.cut, 'Back', [LogicalKeyboardKey.escape]);

  const YfKey(this.place, this.words, this.any, {this.command = false, this.shift = false, this.character, this.says});

  final KeyPlace place;
  final String words;

  /// Any of these.
  final List<LogicalKeyboardKey> any;

  /// With the control key, on a Mac with the command key.
  final bool command;
  final bool shift;

  /// Found by what it writes, because it lies elsewhere on every keyboard.
  final String? character;
  final String? says;

  static const digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  static bool get _mac => Platform.isMacOS || Platform.isIOS;

  /// How it is written on the caps, one after the other.
  List<String> get caps => [
    if (command) _mac ? '⌘' : 'Ctrl',
    if (shift) _mac ? '⇧' : 'Shift',
    says ?? character ?? _name(any.first),
  ];

  static String _name(LogicalKeyboardKey k) => switch (k) {
    LogicalKeyboardKey.space => 'Space',
    LogicalKeyboardKey.escape => 'Esc',
    LogicalKeyboardKey.delete => 'Del',
    LogicalKeyboardKey.arrowLeft => '←',
    LogicalKeyboardKey.arrowRight => '→',
    LogicalKeyboardKey.arrowUp => '↑',
    LogicalKeyboardKey.arrowDown => '↓',
    _ => k.keyLabel,
  };

  SingleActivator _activator(LogicalKeyboardKey k) =>
      SingleActivator(k, control: command && !_mac, meta: command && _mac, shift: shift);

  /// For the menu of a Mac.
  SingleActivator get activator => _activator(any.first);

  /// Which of its keys was pressed, or -1.
  int pressed(KeyEvent e) {
    final now = HardwareKeyboard.instance;
    if (character != null) {
      return e is KeyDownEvent && e.character == character && !now.isControlPressed && !now.isMetaPressed ? 0 : -1;
    }
    for (final (i, k) in any.indexed) {
      if (_activator(k).accepts(e, now)) return i;
      // Digits have a second place on the keyboard.
      final pad = _pad[k];
      if (pad != null && _activator(pad).accepts(e, now)) return i;
    }
    return -1;
  }

  static final _pad = {
    LogicalKeyboardKey.digit0: LogicalKeyboardKey.numpad0,
    LogicalKeyboardKey.digit1: LogicalKeyboardKey.numpad1,
    LogicalKeyboardKey.digit2: LogicalKeyboardKey.numpad2,
    LogicalKeyboardKey.digit3: LogicalKeyboardKey.numpad3,
    LogicalKeyboardKey.digit4: LogicalKeyboardKey.numpad4,
    LogicalKeyboardKey.digit5: LogicalKeyboardKey.numpad5,
    LogicalKeyboardKey.digit6: LogicalKeyboardKey.numpad6,
    LogicalKeyboardKey.digit7: LogicalKeyboardKey.numpad7,
    LogicalKeyboardKey.digit8: LogicalKeyboardKey.numpad8,
    LogicalKeyboardKey.digit9: LogicalKeyboardKey.numpad9,
    LogicalKeyboardKey.enter: LogicalKeyboardKey.numpadEnter,
  };
}

/// Binds keys for what is inside of it. While somebody types into a field, only keys with a command work.
class KeyBinds extends StatefulWidget {
  const KeyBinds({
    super.key,
    required this.binds,
    required this.child,
    this.autofocus = false,
    this.onKeyEvent,
    this.onFocusChange,
  });

  /// The number is which of its keys it was, for the digits.
  final Map<YfKey, void Function(int)> binds;
  final Widget child;

  /// Set on a page, so that its keys work at once, and again when a button that had the focus is gone.
  final bool autofocus;

  /// Sees each key first, also when it is let go.
  final FocusOnKeyEventCallback? onKeyEvent;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<KeyBinds> createState() => _KeyBindsState();
}

class _KeyBindsState extends State<KeyBinds> {
  late final _node = FocusNode(debugLabel: 'keys', skipTraversal: true, canRequestFocus: widget.autofocus);

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) FocusManager.instance.addListener(_back);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_back);
    _node.dispose();
    super.dispose();
  }

  void _back() {
    if (!mounted || _node.enclosingScope == null) return;
    final lost = FocusManager.instance.primaryFocus == _node.enclosingScope;
    if (lost && (ModalRoute.of(context)?.isCurrent ?? true)) _node.requestFocus();
  }

  static bool get _typing =>
      FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;

  KeyEventResult _on(FocusNode node, KeyEvent e) {
    if (!_typing && widget.onKeyEvent?.call(node, e) == KeyEventResult.handled) return KeyEventResult.handled;
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final typing = _typing;
    for (final b in widget.binds.entries) {
      if (typing && !b.key.command && b.key != YfKey.full) continue;
      final i = b.key.pressed(e);
      if (i < 0) continue;
      b.value(i);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    autofocus: widget.autofocus,
    includeSemantics: false,
    onKeyEvent: _on,
    onFocusChange: widget.onFocusChange,
    child: widget.child,
  );
}
