import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:yf_kit/yf_kit.dart';

import '../core/bridge/api/desk.dart' as rust;
import '../core/bridge/api/photo.dart' as rust;
import '../core/cameras.dart';
import '../core/errors.dart';
import '../core/files/places.dart';
import '../core/files/share.dart';
import '../core/keys.dart';
import '../core/rust.dart';
import '../core/settings.dart';
import '../core/slots.dart';
import '../core/widgets/glass.dart';
import 'batch.dart';
import 'door.dart';
import 'files.dart';
import 'pick_camera.dart';
import 'preview.dart';
import 'watch.dart';

/// Many photos with one look: what they are, how the chosen one will look, and how they are made.
class BatchPage extends ConsumerStatefulWidget {
  const BatchPage({super.key});

  @override
  ConsumerState<BatchPage> createState() => _BatchPageState();
}

class _BatchPageState extends ConsumerState<BatchPage> {
  String? _shown;

  Batch get _batch => ref.read(batchProvider.notifier);

  void _go() {
    final s = ref.read(batchProvider);
    if (s.running) return _batch.pause();
    if (s.asking > 0) _batch.start();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    final items = ref.watch(batchProvider.select((s) => s.items));
    final shown =
        items.where((i) => i.path == _shown).firstOrNull ??
        items.where((i) => i.step != BatchStep.failed).firstOrNull ??
        items.firstOrNull;
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.go: (_) => _go(), YfKey.backFromBatch: (_) => context.pop()},
      child: Scaffold(
        body: SafeArea(
          minimum: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Row(
                spacing: 10,
                children: [
                  GlassButton(icon: Ph.caretLeft, label: 'Back', size: 44, onTap: context.pop),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: YfText('Many photos at once', style: YfType.heading.copyWith(color: c.ink)),
                    ),
                  ),
                  GlassButton(
                    icon: Ph.folderOpen,
                    label: 'Add a folder',
                    size: 44,
                    onTap: () => unawaited(ref.read(filesProvider).askFolder()),
                  ),
                  GlassButton(
                    icon: Ph.plus,
                    label: 'Add photos',
                    size: 44,
                    onTap: () => unawaited(ref.read(filesProvider).ask()),
                  ),
                ],
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final wide = box.maxWidth >= 760;
                    final look = _Look(photo: shown?.path);
                    final photos = items.isEmpty
                        ? const _Nothing()
                        : _Photos(shown: shown?.path, onShow: (path) => setState(() => _shown = path));
                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 14,
                        children: [
                          Expanded(child: photos),
                          SizedBox(width: (box.maxWidth * 0.36).clamp(320, 420), child: look),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Expanded(flex: 2, child: photos),
                        Expanded(flex: 3, child: look),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Nothing extends ConsumerWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListView(
    children: [
      const _Watching(),
      const SizedBox(height: 36),
      YfEmpty(
        icon: Ph.stack,
        title: 'Drop photos or folders',
        detail: 'They all get the look on this page, one after the other. The files themselves stay as they are.',
        action: YfPrimaryButton(
          label: 'Choose a folder',
          icon: Ph.folderOpen,
          onTap: () => unawaited(ref.read(filesProvider).askFolder()),
        ),
      ),
    ],
  );
}

/// The photos as small pictures, with what became of each.
class _Photos extends ConsumerWidget {
  const _Photos({required this.shown, required this.onShow});
  final String? shown;
  final ValueChanged<String> onShow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(batchProvider.select((s) => s.items));
    final wrong = [
      for (final i in items)
        if (i.step == BatchStep.failed) i,
    ];
    final c = context.yf;
    return CustomScrollView(
      slivers: [
        const SliverPadding(
          padding: EdgeInsets.only(bottom: 12),
          sliver: SliverToBoxAdapter(child: _Watching()),
        ),
        if (wrong.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 12),
            sliver: SliverToBoxAdapter(
              child: YfCard(
                color: c.warnSoft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: YfText(
                            wrong.length == 1 ? 'One photo did not work' : '${wrong.length} photos did not work',
                            style: YfType.strong.copyWith(color: c.ink),
                          ),
                        ),
                        Tap(
                          label: 'Try them again',
                          round: 12,
                          tip: false,
                          onTap: ref.read(batchProvider.notifier).again,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: YfText('Try again', style: YfType.strong.copyWith(color: c.accentText)),
                          ),
                        ),
                      ],
                    ),
                    for (final i in wrong.take(6))
                      YfText('${p.basename(i.path)}: ${i.wrong}', style: YfType.caption.copyWith(color: c.inkSoft)),
                    if (wrong.length > 6)
                      YfText('and ${wrong.length - 6} more', style: YfType.caption.copyWith(color: c.inkSoft)),
                  ],
                ),
              ),
            ),
          ),
        SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 148,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
          ),
          itemCount: items.length,
          itemBuilder: (_, i) => _Photo(items[i], on: items[i].path == shown, onShow: onShow),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
      ],
    );
  }
}

class _Photo extends ConsumerWidget {
  const _Photo(this.item, {required this.on, required this.onShow});
  final BatchItem item;
  final bool on;
  final ValueChanged<String> onShow;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.yf;
    final name = p.basename(item.path);
    final (icon, words) = switch (item.step) {
      BatchStep.waiting => (null, ''),
      BatchStep.working => (Ph.hourglassMedium, ', being developed'),
      BatchStep.done => (PhFill.checkCircle, ', done'),
      BatchStep.failed => (PhFill.warningCircle, ', ${item.wrong}'),
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        Tap(
          label: '$name$words',
          selected: on,
          round: 16,
          tip: false,
          onTap: () => onShow(item.path),
          child: Container(
            width: double.infinity,
            height: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(16)),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: on ? c.accent : c.line, width: on ? 2.5 : 1),
            ),
            child: AnimatedOpacity(
              opacity: item.step == BatchStep.done || item.step == BatchStep.failed ? 0.55 : 1,
              duration: pace(context, 200),
              child: FileThumb(item.path),
            ),
          ),
        ),
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: IgnorePointer(
            child: Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: c.surface.withValues(alpha: 0.86),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: YfType.small.copyWith(color: c.ink),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (icon != null)
          Positioned(
            left: 8,
            top: 8,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: c.surface, shape: BoxShape.circle),
                child: Icon(icon, size: 20, color: item.step == BatchStep.failed ? c.warn : c.accentText),
              ),
            ),
          ),
        if (item.step == BatchStep.waiting)
          Positioned(
            right: 0,
            top: 0,
            child: Tap(
              label: 'Take $name out',
              onTap: () => ref.read(batchProvider.notifier).remove(item.path),
              child: Container(
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(color: c.surface.withValues(alpha: 0.86), shape: BoxShape.circle),
                child: Icon(Ph.x, size: 13, color: c.ink),
              ),
            ),
          ),
      ],
    );
  }
}

/// The look, and the button that starts it.
class _Look extends ConsumerWidget {
  const _Look({required this.photo});
  final String? photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.yf;
    final look = ref.watch(batchLookProvider);
    final cameras = ref.watch(camerasProvider).value ?? const <Camera>[];
    final camera = cameras.where((x) => x.id == look.camera).firstOrNull;
    void use(BatchLook l) => ref.read(batchProvider.notifier).use(l);
    if (camera == null) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (photo != null) _Preview(photo!, look, camera),
                YfCard.rows([
                  _CameraRow(
                    camera,
                    onTap: () async {
                      final to = await pickCamera(context, now: camera.id);
                      if (to != null) use(look.copyWith(camera: to.id));
                    },
                  ),
                  YfSliderRow(
                    label: 'Strength',
                    value: look.strength * 100,
                    onChanged: (v) => use(look.copyWith(strength: v.roundToDouble() / 100)),
                  ),
                  YfSwitchRow(
                    icon: Ph.calendarBlank,
                    title: 'Date',
                    detail: 'Of the day the photo was taken',
                    value: look.date,
                    onChanged: (v) => use(look.copyWith(date: v)),
                  ),
                  YfSwitchRow(
                    icon: Ph.imageSquare,
                    title: 'Frame and glass',
                    detail: 'As on the camera page',
                    value: look.paper,
                    onChanged: (v) => use(look.copyWith(paper: v)),
                  ),
                ]),
                YfCard.rows([
                  YfText('Where they go', style: YfType.strong.copyWith(color: c.ink)),
                  YfSegmented<bool>(
                    value: look.roll,
                    onChanged: (v) => use(look.copyWith(roll: v)),
                    values: const [false, true],
                    labels: const ['Into a folder', 'Into the roll'],
                  ),
                  if (look.roll)
                    const Hint('The original is copied as well, so every look can be changed later.')
                  else ...[
                    _Folder(look),
                    _Name(look, photo: photo),
                    YfText('Longest side', style: YfType.caption.copyWith(color: c.inkSoft)),
                    YfChips<int>(
                      inCard: true,
                      value: look.longest,
                      onChanged: (v) => use(look.copyWith(longest: v)),
                      choices: const [
                        YfChoice(0, 'As it is'),
                        YfChoice(4000, '4000'),
                        YfChoice(2048, '2048'),
                        YfChoice(1080, '1080'),
                      ],
                    ),
                    YfSliderRow(
                      label: 'Quality',
                      value: look.quality.toDouble(),
                      min: 50,
                      unit: '',
                      onChanged: (v) => use(look.copyWith(quality: v.round())),
                    ),
                  ],
                ]),
              ],
            ),
          ),
        ),
        const _Start(),
      ],
    );
  }
}

class _CameraRow extends ConsumerWidget {
  const _CameraRow(this.camera, {required this.onTap});
  final Camera camera;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.yf;
    return Tap(
      label: 'Camera, ${camera.name}. Choose another',
      round: 14,
      tip: false,
      onTap: onTap,
      child: Row(
        spacing: 12,
        children: [
          SizedBox(width: 64, height: 48, child: Center(child: ref.watch(bodyPictureProvider)(camera, 60))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(camera.name, style: YfType.strong.copyWith(color: c.ink)),
                YfText(
                  camera.note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: YfType.caption.copyWith(color: c.inkSoft),
                ),
              ],
            ),
          ),
          Icon(Ph.caretRight, size: 16, color: c.inkFaint),
        ],
      ),
    );
  }
}

/// The chosen photo exactly as it will be, only smaller.
class _Preview extends ConsumerStatefulWidget {
  const _Preview(this.path, this.look, this.camera);
  final String path;
  final BatchLook look;
  final Camera camera;

  @override
  ConsumerState<_Preview> createState() => _PreviewState();
}

class _PreviewState extends ConsumerState<_Preview> {
  late Future<rust.PhotoHead> _head = _read();
  Future<rust.PhotoHead> _read() => Rust.ready().then((_) => rust.photoHead(path: widget.path));

  @override
  void didUpdateWidget(_Preview old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _head = _read();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    final from = ref.watch(settingsProvider);
    final room = MediaQuery.sizeOf(context).height;
    return Container(
      height: (room * 0.32).clamp(150, 360),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(16)),
      padding: const EdgeInsets.all(8),
      child: FutureBuilder(
        future: _head,
        builder: (context, got) {
          if (got.hasError) {
            return Center(
              child: YfText(
                batchWords(got.error!),
                textAlign: TextAlign.center,
                style: YfType.caption.copyWith(color: c.inkSoft),
              ),
            );
          }
          final head = got.data;
          final (recipe, shape) = head == null
              ? (null, 1.0)
              : widget.look.recipe(widget.camera, from, widget.path, head);
          return Semantics(
            image: true,
            label: YfWords.of('${p.basename(widget.path)} with ${widget.camera.name}'),
            child: Developed(
              recipe == null
                  ? null
                  : rust.Develop(
                      from: widget.path,
                      recipe: recipe.write(),
                      shape: shape,
                      mirror: false,
                      zoom: 1,
                      longest: 900,
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _Folder extends ConsumerWidget {
  const _Folder(this.look);
  final BatchLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usual = usualFolder(ref.watch(placesProvider));
    final to = look.folder ?? usual;
    return YfRow(
      icon: Ph.folder,
      title: to == null ? 'Beside each photo' : p.basename(to),
      detail: to == null
          ? 'Choose a folder to have them together'
          : to == usual
          ? 'In your pictures'
          : p.dirname(to),
      onTap: () async {
        final f = await getDirectoryPath(initialDirectory: to != null && Directory(to).existsSync() ? to : null);
        if (f != null) await ref.read(batchProvider.notifier).into(f);
      },
    );
  }
}

/// The pattern of the names, with what it makes of the first photo.
class _Name extends ConsumerStatefulWidget {
  const _Name(this.look, {required this.photo});
  final BatchLook look;
  final String? photo;

  @override
  ConsumerState<_Name> createState() => _NameState();
}

class _NameState extends ConsumerState<_Name> {
  late final _text = TextEditingController(text: widget.look.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _use(String name) => ref.read(batchProvider.notifier).use(widget.look.copyWith(name: name));

  void _put(String word) {
    final t = _text.text, s = _text.selection;
    final at = s.isValid ? s.start : t.length, end = s.isValid ? s.end : t.length;
    _text.value = TextEditingValue(
      text: t.replaceRange(at, end, word),
      selection: TextSelection.collapsed(offset: at + word.length),
    );
    _use(_text.text);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.yf;
    final example = FutureBuilder(
      future: Rust.ready(),
      builder: (_, ready) => Hint(
        ready.connectionState != ConnectionState.done || ready.hasError
            ? ''
            : 'Like ${rust.finishedName(pattern: widget.look.name, photo: widget.photo ?? 'IMG 1.jpg', camera: widget.look.camera, number: 1, taken: '2026-12-30T20:15')}.jpg',
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        YfField(controller: _text, hint: 'Names', icon: Ph.textAa, onChanged: _use),
        example,
        Wrap(
          spacing: 6,
          children: [
            for (final (word, says) in const [
              ('{name}', 'Name'),
              ('{camera}', 'Camera'),
              ('{number}', 'Number'),
              ('{date}', 'Date'),
              ('{time}', 'Time'),
            ])
              Tap(
                label: 'Put in: $says',
                round: 12,
                tip: false,
                onTap: () => _put(word),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: c.raised, borderRadius: BorderRadius.circular(12)),
                  child: YfText(says, style: YfType.caption.copyWith(color: c.ink)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// How far it is, and the one strong button.
class _Start extends ConsumerWidget {
  const _Start();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.yf;
    final s = ref.watch(batchProvider);
    final look = ref.watch(batchLookProvider);
    final batch = ref.read(batchProvider.notifier);
    final waiting = s.asking, working = s.items.where((i) => i.step == BatchStep.working).firstOrNull;
    final begun = s.items.any((i) => i.look == null && i.step != BatchStep.waiting);
    if (s.items.isEmpty) return const SizedBox();
    final part = s.over / s.items.length;
    final done = s.count(BatchStep.done);
    final many = done == 1 ? 'One photo is ready' : '$done photos are ready';
    Future<void> show() async {
      final last = s.items.lastWhere((i) => i.out != null).out!;
      if (Platform.isMacOS) return ref.read(deskDoorProvider).show(last);
      try {
        await shareFiles([last]);
      } on YfTrouble catch (e) {
        ref.read(filesProvider).say(e.trouble.what);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (s.trouble != null)
          YfText('${s.trouble!.what} ${s.trouble!.out}', style: YfType.strong.copyWith(color: c.warn)),
        if (s.over > 0 || s.busy) ...[
          Semantics(
            liveRegion: true,
            child: Row(
              children: [
                Expanded(
                  child: YfText(
                    s.finished ? many : '${s.over} of ${s.items.length}',
                    style: YfType.strong.copyWith(color: c.ink),
                  ),
                ),
                if (s.running && s.left != null) Hint(s.left!),
                if (!s.running && working != null)
                  Hint(working.look == null ? 'Finishing the one at hand' : 'From the watched folder'),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: part, minHeight: 6, color: c.accent, backgroundColor: c.line),
          ),
        ],
        if (s.running)
          YfPrimaryButton(label: 'Pause', icon: Ph.pause, onTap: batch.pause)
        else if (waiting > 0)
          YfPrimaryButton(
            label: begun ? 'Go on' : (waiting == 1 ? 'Develop one photo' : 'Develop $waiting photos'),
            icon: Ph.play,
            onTap: batch.start,
          )
        else if (s.trouble != null)
          // Only those of the watched folder are left, and nobody else would start them again.
          YfPrimaryButton(label: 'Go on', icon: Ph.play, onTap: batch.startOwn)
        else if (done > 0 && look.roll)
          YfPrimaryButton(label: 'Show the roll', icon: Ph.images, onTap: () => context.push('/roll'))
        else if (done > 0)
          YfPrimaryButton(label: 'Show them', icon: Ph.folderOpen, onTap: () => unawaited(show())),
        if (!s.running) YfQuietButton(label: 'Clear the list', onTap: batch.clear),
      ],
    );
  }
}

/// The folder that is watched, or how to begin with one.
class _Watching extends ConsumerWidget {
  const _Watching();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(watcherProvider);
    final watcher = ref.read(watcherProvider.notifier);
    if (w == null) {
      return YfCard(
        child: YfRow(
          icon: Ph.eye,
          title: 'Watch a folder',
          detail: 'New photos in it get this look by themselves',
          onTap: () async {
            final look = ref.read(batchLookProvider);
            final f = await getDirectoryPath();
            // Finished ones go into a folder inside, unless the person has another one in mind later.
            if (f != null) await watcher.start(f, look.copyWith(folder: () => null, roll: look.roll));
          },
        ),
      );
    }
    final what = !w.there
        ? 'It is not there now. yfcm waits for it.'
        : !w.on
        ? 'Paused'
        : w.made == 0
        ? 'Waiting for new photos, with ${w.look.camera}'
        : '${w.made} since the start, with ${w.look.camera}';
    return YfCard(
      child: YfRow(
        icon: Ph.eye,
        title: p.basename(w.folder),
        detail: what,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            GlassButton(
              icon: w.on ? Ph.pause : Ph.play,
              label: w.on ? 'Stop looking for a while' : 'Go on',
              size: 44,
              onTap: () => unawaited(watcher.turn(on: !w.on)),
            ),
            GlassButton(icon: Ph.x, label: 'Watch it no more', size: 44, onTap: () => unawaited(watcher.end())),
          ],
        ),
      ),
    );
  }
}
