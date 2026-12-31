import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

import '../core/albums.dart';
import '../core/keys.dart';
import '../core/look/pieces.dart';
import '../core/shots.dart';
import '../core/widgets/glass.dart';
import '../core/words_of_time.dart';
import 'actions.dart';
import 'bring_in.dart';
import 'photo.dart';
import 'grid_page.dart';
import 'shot_grid.dart';
import 'sorting.dart';

String albumWay(String name) => Uri(path: '/album', queryParameters: {'name': name}).toString();
String filmRollWay(String id) => Uri(path: '/album', queryParameters: {'roll': id}).toString();

/// Albums, trips and rolls, and everything else that has to do with all photos together.
class CollectionsPage extends ConsumerWidget {
  const CollectionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(albumsProvider);
    final rolls = ref.watch(filmRollsProvider);
    final open = ref.watch(albumProvider)?.name;
    final gone = ref.watch(shotsProvider.select((l) => l.where((s) => s.gone != null).length));
    final trips = [
      for (final a in all)
        if (a.trip) a,
    ];
    void go(String way) => unawaited(context.push(way));
    Widget row(IconData icon, String title, String detail, VoidCallback onTap) =>
        YfRow(icon: icon, title: title, detail: detail, onTap: onTap);
    return KeyBinds(
      autofocus: true,
      binds: {YfKey.backFromAll: (_) => context.pop()},
      child: YfPage(
        title: 'Collections',
        maxWidth: 860,
        actions: [
          YfIconButton(icon: Ph.plus, label: 'New album or trip', onTap: () => unawaited(newAlbum(context, ref))),
        ],
        children: [
          _Covers(
            title: 'Albums',
            none: 'For friends, a project, or whatever you like.',
            albums: [
              for (final a in all)
                if (!a.trip) a,
            ],
            open: open,
            onNew: () => unawaited(newAlbum(context, ref)),
          ),
          if (trips.isNotEmpty) _Covers(title: 'Trips', albums: trips, open: open),
          if (rolls.isNotEmpty) _Covers(title: 'Rolls of film', albums: rolls),
          YfCard.rows([
            row(
              Ph.downloadSimple,
              'Bring photos in',
              'From your library, files or the clipboard',
              () => unawaited(bringIn(context, ref)),
            ),
            row(Ph.mapTrifold, 'Places', 'Your photos on a map', () => go('/places')),
            row(Ph.lockKey, 'Private', 'Locked with your code, or your face', () => go('/private')),
            row(Ph.trash, 'Bin', gone == 0 ? 'Empty' : counted(gone, 'photo'), () => go('/bin')),
          ]),
          YfCard.rows([
            row(Ph.filmStrip, 'Your year', 'In pictures, made when you open it', () => go('/year')),
            row(Ph.chartBar, 'Your numbers', 'Cameras, hours and light', () => go('/mine')),
            row(Ph.textAa, 'Word of the day', 'One word for a photo, if you like', () => go('/word')),
          ]),
          YfCard.rows([
            row(Ph.copy, 'Doubles and blurred', 'yfcm looks for them, and you decide', () => go('/same')),
            row(Ph.chartDonut, 'Room', 'What takes how much, and which originals stay', () => go('/room')),
            row(Ph.devices, 'Between devices', 'Photos to your computer, or from your phone', () => go('/near')),
            row(Ph.archive, 'Backup', 'Everything in one file, and back', () => go('/backup')),
          ]),
        ],
      ),
    );
  }
}

/// Covers with their names, as many beside each other as fit.
class _Covers extends StatelessWidget {
  const _Covers({required this.title, required this.albums, this.open, this.none, this.onNew});
  final String title;
  final List<PhotoAlbum> albums;

  /// The album that new photos go into.
  final String? open;
  final String? none;
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      YfSection(title, note: albums.isEmpty ? null : '${albums.length}'),
      LayoutBuilder(
        builder: (context, box) {
          final n = (box.maxWidth / MediaQuery.textScalerOf(context).scale(112)).floor().clamp(2, 6);
          final wide = (box.maxWidth - 12 * (n - 1)) / n;
          return Wrap(
            spacing: 12,
            runSpacing: 14,
            children: [
              for (final a in albums)
                SizedBox(
                  width: wide,
                  child: _Cover(a, size: wide, open: a.name == open),
                ),
              if (onNew != null && albums.length % n != 0 || albums.isEmpty && onNew != null)
                SizedBox(
                  width: wide,
                  child: _New(size: wide, onTap: onNew!),
                ),
            ],
          );
        },
      ),
      if (albums.isEmpty && none != null) YfText(none!, style: YfType.caption.copyWith(color: context.yf.inkSoft)),
    ],
  );
}

class _New extends StatelessWidget {
  const _New({required this.size, required this.onTap});
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tap(
    label: 'New album or trip',
    round: 16,
    onTap: onTap,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.yf.line, width: 1.5),
      ),
      child: Icon(Ph.plus, size: 28, color: context.yf.inkSoft),
    ),
  );
}

class _Cover extends StatelessWidget {
  const _Cover(this.album, {required this.size, required this.open});
  final PhotoAlbum album;
  final double size;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    final a = album;
    final when = a.shots.isEmpty ? null : spanWords(a.shots.last.taken, a.shots.first.taken);
    final many = a.shots.isEmpty ? 'Empty' : counted(a.shots.length, 'photo');
    final says = a.trip || a.roll != null ? (when ?? many) : many;
    return Tap(
      label: '${a.name}, $many${open ? ', new photos go here' : ''}',
      round: 16,
      tip: false,
      onTap: () => unawaited(context.push(a.roll == null ? albumWay(a.name) : filmRollWay(a.roll!.id))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              SizedBox.square(
                dimension: size,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: a.cover == null
                      ? ColoredBox(
                          color: p.raised,
                          child: Icon(a.trip ? Ph.suitcaseRolling : Ph.folder, size: 34, color: p.inkFaint),
                        )
                      : SmallPhoto(a.cover!, size: size),
                ),
              ),
              if (open)
                Positioned(
                  left: 8,
                  top: 8,
                  child: Glass(
                    radius: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    child: YfText('Open', style: YfType.small.copyWith(color: p.ink)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            a.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: YfType.strong.copyWith(color: p.ink),
          ),
          YfText(
            says,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: YfType.caption.copyWith(color: p.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// Asks for a name, and whether it is a trip.
Future<void> newAlbum(BuildContext context, WidgetRef ref) async {
  final said = await showYfSheet<(String, bool)>(context, builder: (_) => const _NameSheet());
  if (said == null || !context.mounted) return;
  ref.read(albumsDoer).make(said.$1, trip: said.$2);
  unawaited(context.push(albumWay(said.$1)));
}

class _NameSheet extends StatefulWidget {
  const _NameSheet({this.name = '', this.trip});

  /// The name it has already, when it gets another one.
  final String name;
  final bool? trip;

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  late final _name = TextEditingController(text: widget.name);
  late bool _trip = widget.trip ?? false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.pop(context, (name, _trip));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.yf;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        YfText(widget.name.isEmpty ? 'New album' : 'Change the album', style: YfType.heading.copyWith(color: p.ink)),
        YfField(controller: _name, hint: 'Its name', autofocus: true, onSubmitted: (_) => _done()),
        YfSegmented<bool>(
          value: _trip,
          values: const [false, true],
          labels: const ['Album', 'Trip'],
          onChanged: (v) => setState(() => _trip = v),
        ),
        ListenableBuilder(
          listenable: _name,
          builder: (_, _) => YfPrimaryButton(
            label: widget.name.isEmpty ? 'Make it' : 'Done',
            onTap: _name.text.trim().isEmpty ? null : _done,
          ),
        ),
      ],
    );
  }
}

/// One album, trip or roll of film.
class AlbumPage extends ConsumerWidget {
  const AlbumPage({super.key, this.name = '', this.roll});
  final String name;

  /// The roll of film, when it is one.
  final String? roll;

  Future<void> _change(BuildContext context, WidgetRef ref, PhotoAlbum a) async {
    final how = ref.read(albumsDoer);
    final what = await showYfSheet<String>(
      context,
      builder: (context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          YfRow(icon: Ph.pencilSimple, title: 'Change its name', onTap: () => Navigator.pop(context, 'name')),
          YfRow(
            icon: Ph.trash,
            title: 'Take the album apart',
            detail: 'Its photos stay in the roll',
            onTap: () => Navigator.pop(context, 'apart'),
          ),
        ],
      ),
    );
    if (what == null || !context.mounted) return;
    if (what == 'name') {
      final said = await showYfSheet<(String, bool)>(
        context,
        builder: (_) => _NameSheet(name: a.name, trip: a.trip),
      );
      if (said == null) return;
      await how.rename(a.name, said.$1);
      how.make(said.$1, trip: said.$2);
      if (context.mounted) context.pushReplacement(albumWay(said.$1));
      return;
    }
    final yes = await askFirst(
      context,
      title: 'Take ${a.name} apart?',
      says: 'The album goes. Its photos stay in the roll.',
      yes: 'Take it apart',
      no: 'Keep it',
    );
    if (!yes) return;
    await how.dissolve(a.name);
    if (context.mounted) context.pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.yf;
    final film = roll != null;
    final a =
        (film
                ? ref.watch(filmRollsProvider).where((x) => x.roll!.id == roll)
                : ref.watch(albumsProvider).where((x) => x.name == name))
            .firstOrNull ??
        PhotoAlbum(name, const []);
    final open = ref.watch(albumProvider);
    final isOpen = !film && open?.name == a.name;
    final by = ref.watch(sortProvider);
    return ShotGrid(
      title: a.name,
      shots: film ? a.shots.reversed.toList() : a.shots,
      by: film ? SortBy.day : by,
      whole: false,
      album: film ? null : a.name,
      onCover: film
          ? null
          : (s) {
              ref.read(albumsDoer).cover(a.name, s);
              showYfToast(context, 'It stands for ${a.name} now.');
            },
      buttons: [
        if (!film)
          GlassButton(
            icon: Ph.dotsThree,
            label: 'Change the album',
            size: 44,
            onTap: () => unawaited(_change(context, ref, a)),
          ),
      ],
      above: [
        if (a.shots.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: YfText(
              spanWords(a.shots.last.taken, a.shots.first.taken),
              style: YfType.body.copyWith(color: p.inkSoft),
            ),
          ),
        if (!film)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SwitchChip(
                  'New photos go here',
                  on: isOpen,
                  onTap: (v) => ref.read(albumProvider.notifier).open(v ? a.name : null),
                ),
                if (isOpen)
                  SwitchChip(
                    'Remember its camera',
                    on: open!.look != null,
                    onTap: (v) => ref.read(albumProvider.notifier).remember(v),
                  ),
              ],
            ),
          ),
        if (!film && a.shots.length > 1) SortRow(count: a.shots.length),
      ],
      empty: YfEmpty(
        icon: a.trip ? Ph.suitcaseRolling : Ph.folderOpen,
        title: 'Nothing in here yet',
        detail: isOpen
            ? 'The next photos you take go in here.'
            : 'Let new photos go here, or choose some in the roll and put them in.',
      ),
    );
  }
}
